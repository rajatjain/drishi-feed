"""Inspect an uploaded EPUB without extracting publisher files to disk."""

from zipfile import BadZipFile, ZipFile
from lxml import etree

MEDIA_TYPE = "application/epub+zip"


def metadata(file):
    def xml(archive, path):
        entry = archive.getinfo(path)
        if entry.file_size > 2 * 1024 * 1024:
            raise ValueError("The EPUB package metadata is too large.")
        return etree.fromstring(archive.read(entry), parser=etree.XMLParser(resolve_entities=False, no_network=True))

    try:
        with ZipFile(file) as book:
            entries = book.infolist()
            if len(entries) > 10000 or sum(entry.file_size for entry in entries) > 512 * 1024 * 1024:
                raise ValueError("This EPUB exceeds the expanded book size limit.")
            if book.getinfo("mimetype").file_size != len(MEDIA_TYPE) or book.read("mimetype") != MEDIA_TYPE.encode():
                raise ValueError("Choose a valid EPUB file.")
            container = xml(book, "META-INF/container.xml")
            package = xml(book, container.find(".//{*}rootfile").get("full-path"))
            if package.find(".//{*}spine/{*}itemref") is None:
                raise ValueError("This EPUB has no readable chapters.")
            if "META-INF/encryption.xml" in book.namelist():
                encryption = xml(book, "META-INF/encryption.xml")
                font_algorithms = {"http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"}
                if any(node.get("Algorithm") not in font_algorithms for node in encryption.iterfind(".//{*}EncryptionMethod")):
                    raise ValueError("DRM-protected EPUBs cannot be opened.")
            return tuple((package.findtext(".//{*}metadata/{*}" + key) or "").strip()[:500] for key in ("title", "creator"))
    except (AttributeError, TypeError, KeyError, BadZipFile, RuntimeError, OSError, etree.XMLSyntaxError) as error:
        raise ValueError("This file couldn’t be read as an EPUB.") from error
    finally:
        file.seek(0)
