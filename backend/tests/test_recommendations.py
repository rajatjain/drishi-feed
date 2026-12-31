import json
from uuid import uuid4

from sqlalchemy import select

from drishi_feed import auth, recommendations as rec
from drishi_feed.db import Account, Article, ArticleRating, Feed, FeedEntry, ReadingProfile, now, write

BASE = "/api/v1/recommendations"
WORKER = {"Authorization": "Bearer paired-worker"}
CLAIM = "/api/v1/ai/claim"
COMPLETE = "/api/v1/ai/complete"


def test_for_you(backend_config, start_backend, account_headers):
    with start_backend(backend_config) as (app, client):
        user, other = account_headers(app, "reader", "other")
        engine = app.state.engine
        ids = [str(uuid4()) for _ in range(4)]
        with write(engine) as db:
            owner = db.scalar(select(Account.id).where(Account.username == "reader"))
            feed = Feed(id=str(uuid4()), account_id=owner, title="Tech", url="https://example.org/feed")
            db.add(feed)
            for index, key in enumerate(ids):
                db.add(Article(id=key, account_id=owner, title=f"Article {index}", word_count=440,
                               url=f"https://example.org/{index}", read=index == 3, starred=index == 3,
                               saved_at=now() if index else None))
            db.flush()
            for key in ids[:2]:
                db.add(FeedEntry(feed_id=feed.id, key=key, article_id=key))
            rec.schedule(db, now())
            assert not db.get(ReadingProfile, owner)

        def save(text):
            response = client.put(BASE + "/profile", headers=user,
                                  json=dict(text=text, token_digest=auth.digest("paired-worker")))
            assert response.status_code == 204, response.text

        def picks():
            return client.get(BASE, headers=user).json()["picks"]

        save("  ")
        assert client.post(BASE + "/refresh", headers=user).status_code == 409
        assert client.post(CLAIM, headers=WORKER).status_code == 401
        save("AI")
        assert client.get(BASE, headers=other).json()["status"] == "inactive"
        assert client.post(CLAIM, headers=other).status_code == 401
        job = client.post(CLAIM, headers=WORKER).json()
        assert "Article 3" in job["prompt"]
        assert client.post(CLAIM, headers=WORKER).status_code == 204
        ratings = [dict(id=key, quality=9, relevance=8, tech=True, topic="Engineering",
                        assessment="Worked examples", reason="Matches AI") for key in ids[:3]]
        result = json.dumps(dict(interests="AI", ratings=ratings))
        reply = dict(lease=job["lease"], result=result)
        assert client.post(COMPLETE, headers=WORKER, json=reply).status_code == 204
        assert client.post(COMPLETE, headers=WORKER, json=reply).status_code == 409
        assert sorted(p["id"] for p in picks()) == sorted(ids[:3])
        assert all(p["minutes"] == 2 and p["score"] == 8.4 for p in picks())
        for key, patch in zip(ids, [{"starred": True}, {"read": True}, {"action": "archive"}]):
            assert client.patch("/api/v1/articles/" + key, headers=user, json=patch).is_success
        assert [p["id"] for p in picks()] == [ids[0]]
        with write(engine) as db:
            assert db.get(Article, ids[0]).starred
            assert db.get(Article, ids[1]).read
            assert db.get(Article, ids[2]).location == "archive"
            rec.schedule(db, now() + 2 * rec.DAY)
            assert not db.get(ReadingProfile, owner).pending
            rec.schedule(db, now() + 10 * rec.DAY)
            assert db.get(ReadingProfile, owner).pending == ids[:1]
        old = client.post(CLAIM, headers=WORKER).json()
        assert "cached" in old["prompt"]
        save("Rust")
        assert client.post(COMPLETE, headers=WORKER, json=dict(lease=old["lease"])).status_code == 409
        new = client.post(CLAIM, headers=WORKER).json()
        assert client.post(COMPLETE, headers=WORKER, json=dict(lease=new["lease"], result=result)).status_code == 422
        with write(engine) as db:
            db.get(ReadingProfile, owner).deadline = 0
        retry = client.post(CLAIM, headers=WORKER).json()
        save("")
        assert client.post(COMPLETE, headers=WORKER, json=dict(lease=retry["lease"])).status_code == 401
        with write(engine) as db:
            rec.schedule(db, now() + 20 * rec.DAY)
            assert db.scalar(select(ArticleRating)) is None
            assert db.scalar(select(ReadingProfile)) is None


def test_mac_worker_round_trip(tmp_path, backend_config):
    """Optional real worker + HTTP server. Only the Codex executable is simulated."""
    import os
    import subprocess
    from pathlib import Path

    import pytest
    from test_saved_updates import serve
    from drishi_feed.db import make_engine
    from drishi_feed.main import migrate

    binary = os.getenv("DRISHI_TEST_WORKER")
    if not binary:
        pytest.skip("Set DRISHI_TEST_WORKER to the local DrishiAIWorker binary")
    engine = make_engine(backend_config.db_path)
    migrate(engine)
    with write(engine) as db:
        account = auth.create_local_account(db, backend_config, "demo")
        headers = {"Authorization": f"Bearer {auth.issue_session(db, account.id)}"}
        db.add(Article(id="demo", account_id=account.id, title="Rust", url="https://example.org/rust",
                       saved_at=now(), word_count=500))
    engine.dispose()
    executable = tmp_path / "codex"
    executable.write_text("""#!/usr/bin/python3
import json, sys
for line in sys.stdin:
    msg = json.loads(line)
    if "id" not in msg:
        continue
    method = msg["method"]
    result = {}
    if method == "account/read":
        result = dict(account=dict(type="chatgpt"))
    if method == "thread/start":
        result = dict(thread=dict(id="t"), modelProvider="openai")
    print(json.dumps(dict(id=msg["id"], result=result)), flush=True)
    if method == "turn/start":
        assert "Rust" in msg["params"]["input"][0]["text"]
        rating = dict(id="demo", quality=8, relevance=9, topic="Rust", tech=True,
                      assessment="Clear examples", reason="Practical Rust")
        delta = json.dumps(dict(interests="Rust", ratings=[rating]))
        print(json.dumps(dict(method="item/agentMessage/delta", params=dict(threadId="t", itemId="a", delta=delta))), flush=True)
        print(json.dumps(dict(method="turn/completed", params=dict(threadId="t", turn=dict(status="completed")))), flush=True)
""")
    executable.chmod(0o700)
    with serve(backend_config) as client:
        endpoint = str(client.base_url.join("/api/v1/ai"))
        (tmp_path / "feed.json").write_text(json.dumps(dict(endpoint=endpoint, token="demo")))
        env = dict(os.environ, DRISHI_WORKER_DIRECTORY=str(tmp_path), DRISHI_CODEX=str(executable))
        for text, expected in [("", []), ("Learn Rust", ["demo"])]:
            client.put(BASE + "/profile", headers=headers,
                       json=dict(text=text, token_digest=auth.digest("demo"))).raise_for_status()
            subprocess.run([Path(binary).resolve(), "--once"], env=env, check=True, timeout=15)
            assert [p["id"] for p in client.get(BASE, headers=headers).json()["picks"]] == expected


def test_progress_between_batches(backend_config, start_backend, account_headers):
    with start_backend(backend_config) as (app, client):
        user, = account_headers(app, "reader")
        with write(app.state.engine) as db:
            owner = db.scalar(select(Account.id))
            for index in range(rec.BATCH + 1):
                db.add(Article(id=str(uuid4()), account_id=owner, title="Science", saved_at=now(),
                               url=f"https://example.org/{index}"))
        client.put(BASE + "/profile", headers=user,
                   json=dict(text="science", token_digest=auth.digest("paired-worker"))).raise_for_status()

        def progress():
            return client.get(BASE, headers=user).json()["progress"]

        total = rec.BATCH + 1
        assert progress() == dict(completed=0, total=total, waiting=False)
        with write(app.state.engine) as db:
            db.get(ReadingProfile, owner).queued_at -= 31
        assert progress()["waiting"]
        for expected in [rec.BATCH, total]:
            job = client.post(CLAIM, headers=WORKER).json()
            assert not progress()["waiting"]
            candidates = json.loads(job["prompt"].removeprefix(rec.INSTRUCTIONS))["candidates"]
            ratings = [dict(id=item["id"], quality=9, relevance=8, tech=False, topic="Science",
                            assessment="Research", reason="Interest") for item in candidates]
            reply = dict(lease=job["lease"], result=json.dumps(dict(interests="Science", ratings=ratings)))
            client.post(COMPLETE, headers=WORKER, json=reply).raise_for_status()
            assert progress() == dict(completed=expected, total=total, waiting=False)
        assert client.get(BASE, headers=user).json()["status"] == "ready"
