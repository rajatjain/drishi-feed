"""Publication evidence from the publisher's original HTML, before reader cleanup."""
from datetime import UTC, datetime
import json
import re
from urllib.parse import urlsplit

MONTH = r"(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*"
DATE = re.compile(rf"(?:{MONTH} \d{{1,2}},? \d{{4}}|\d{{1,2}} {MONTH} \d{{4}}|\d{{4}}-\d\d-\d\d)", re.I)
IGNORE = re.compile(r"updated|modified|revised|copyright|related|recommended|©", re.I)


def timestamp(value):
    if not isinstance(value, str) or len(value) > 80:
        return None
    value = " ".join(value.split()).replace("/", "-")
    try:
        date = datetime.fromisoformat(value)
    except ValueError:
        for fmt in ("%B %d %Y", "%b %d %Y", "%d %B %Y", "%d %b %Y"):
            try:
                date = datetime.strptime(value.replace(",", ""), fmt)
                break
            except ValueError:
                continue
        else:
            return None
    if date.tzinfo is None:
        date = date.replace(tzinfo=UTC)
    if 1990 <= date.year and date.date() <= datetime.now(UTC).date():
        return int(date.timestamp())


def structured_dates(tree):
    for script in tree.xpath('//script[@type="application/ld+json"]'):
        try:
            data = json.loads(script.text or "")
        except (ValueError, RecursionError):
            continue
        nodes = data if isinstance(data, list) else [data]
        for root in nodes:
            if not isinstance(root, dict):
                continue
            graph = root.get("@graph", [])
            for node in [root, root.get("mainEntity"), *(graph if isinstance(graph, list) else [])]:
                if not isinstance(node, dict):
                    continue
                kinds = node.get("@type", [])
                if isinstance(kinds, str):
                    kinds = [kinds]
                if isinstance(kinds, list) and any(isinstance(k, str) and k.endswith(
                        ("Article", "BlogPosting", "NewsPosting")) for k in kinds):
                    yield timestamp(node.get("datePublished"))


def header_date(tree):
    headings = tree.xpath("(//h1)[1]")
    if not headings:
        return None
    heading = headings[0]
    for byline in heading.xpath("following::*[position() <= 24][contains(@class, 'byline')]"):
        text = " ".join(byline.text_content().split())
        matches = DATE.findall(text)
        if len(matches) == 1 and not IGNORE.search(text) and not byline.xpath("ancestor::aside|ancestor::footer"):
            if value := timestamp(matches[0]):
                return value
    # Some publishers put the byline just before the title. Never scan the article body.
    candidates = set()
    for axis, limit in (("preceding", 2), ("following", 8)):
        nodes = heading.xpath(f"{axis}::text()[normalize-space() and not(parent::script or parent::style)][position() <= {limit}]")
        if axis == "preceding":
            nodes.reverse()
        for node in nodes:
            text = " ".join(node.split())
            element = node.getparent()
            if node.is_tail:
                element = element.getparent()
            if len(text) > 100 or element.tag in ("h1", "h2", "h3"):
                break
            if element.xpath("ancestor-or-self::nav|ancestor-or-self::footer|ancestor-or-self::aside|ancestor-or-self::figure"):
                break
            if IGNORE.search(text) or IGNORE.search(element.get("class", "") + element.get("itemprop", "")):
                break
            match = DATE.search(text)
            if not match:
                continue
            prefix = text[:match.start()].strip()
            suffix = text[match.end():].strip()
            if prefix and not re.fullmatch(r"(?:published|posted)(?: on)?[: ]*|by .{1,50}[·|,]", prefix, re.I):
                continue
            if suffix and suffix[0] not in "·|•—":
                continue
            if value := timestamp(match.group()):
                candidates.add(value)
    return candidates.pop() if len(candidates) == 1 else None


def publication_dates(tree, url):
    """Return explicit evidence above feed priority and weaker evidence below it."""
    metadata = {}
    for node in tree.xpath("//meta[@content]|//time[@datetime]|//*[@itemprop='datePublished']"):
        key = (node.get("property") or node.get("name") or node.get("itemprop") or "").lower()
        if key in {"article:published_time", "datepublished", "citation_publication_date", "pubdate", "publishdate"}:
            if value := timestamp(node.get("content") or node.get("datetime") or node.text):
                metadata.setdefault(key, set()).add(value)
    dates = set(filter(None, structured_dates(tree)))
    if len(dates) == 1:
        return dates.pop(), None
    for key in ("article:published_time", "datepublished", "citation_publication_date", "pubdate", "publishdate"):
        if len(values := metadata.get(key, ())) == 1:
            return (next(iter(values)), None) if key == "article:published_time" else (None, next(iter(values)))
    for node in tree.xpath("//time[@datetime]"):
        if node.xpath("ancestor::aside|ancestor::footer|ancestor::nav|ancestor::figure"):
            continue
        parent = node.getparent()
        previous = node.getprevious()
        prefix = previous.tail if previous is not None else parent.text
        label = " ".join((node.get("class", ""), node.get("itemprop", ""), node.get("title", ""),
                          parent.get("class", ""), prefix or "", node.text_content()))
        if not IGNORE.search(label) and (re.search(r"publish|pubdate|byline|posted", label, re.I)
                                         or parent.tag == "header" and parent.find(".//h1") is not None):
            if value := timestamp(node.get("datetime")):
                return None, value
    if value := header_date(tree):
        return None, value
    match = re.search(r"/(\d{4}[-/]\d\d[-/]\d\d)(?:/|-[^/]+|$)", urlsplit(url).path)
    return None, timestamp(match[1]) if match else None
