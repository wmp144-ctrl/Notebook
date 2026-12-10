import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/utils/formatting.dart';

/// Where a Word paragraph sits on the page. Null alignment follows the
/// paragraph's own language.
enum DocxAlign { left, center, right }

/// Paragraph kinds the Word writer knows.
enum DocxStyle { title, subtitle, body, heading1, heading2, heading3, quote, listItem }

/// One styled piece of text inside a paragraph.
class DocxSpan {
  const DocxSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.highlight,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;

  /// Foreground colour as ARGB int.
  final int? color;

  /// Background (highlight) colour as ARGB int.
  final int? highlight;
}

/// An image that goes into the document as a real picture.
class DocxPicture {
  const DocxPicture({
    required this.bytes,
    required this.extension,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;

  /// `png`, `jpeg`, `jpg`, `gif` or `bmp`.
  final String extension;
  final int width;
  final int height;
}

/// A media file (audio or video) that is packed inside the .docx file.
class DocxAttachment {
  const DocxAttachment({
    required this.name,
    required this.extension,
    required this.bytes,
  });

  final String name;
  final String extension;
  final Uint8List bytes;
}

/// One paragraph of the exported note.
class DocxBlock {
  const DocxBlock({
    required this.style,
    this.spans = const <DocxSpan>[],
    this.align,
    this.marker,
    this.picture,
    this.attachment,
  });

  final DocxStyle style;
  final List<DocxSpan> spans;

  /// Explicit alignment; null means "the start side of the text's language".
  final DocxAlign? align;

  /// Bullet or number shown before the text of a list row.
  final String? marker;
  final DocxPicture? picture;
  final DocxAttachment? attachment;
}

class _Relationship {
  const _Relationship(this.id, this.type, this.target);

  final String id;
  final String type;
  final String target;
}

/// Builds a Word (`.docx`) file with no external dependencies.
///
/// A .docx file is a ZIP of XML parts. Pictures are written as inline
/// drawings, and audio/video files are stored as parts of the same package, so
/// one .docx carries the whole note.
class DocxWriter {
  DocxWriter({required this.title, this.subtitle = ''});

  final String title;
  final String subtitle;

  static const String _relStyles =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles';
  static const String _relImage =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image';
  static const String _relPackage =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships/package';

  /// Longest side a picture may use, in EMU (1/914400 inch): 6 × 7.5 inch.
  static const int _maxWidthEmu = 5486400;
  static const int _maxHeightEmu = 6858000;

  Uint8List build(List<DocxBlock> blocks) {
    final List<String> body = <String>[
      _paragraph(
        DocxStyle.title,
        <DocxSpan>[DocxSpan(title, bold: true)],
        DocxAlign.center,
      ),
      if (subtitle.trim().isNotEmpty)
        _paragraph(
          DocxStyle.subtitle,
          <DocxSpan>[DocxSpan(subtitle)],
          DocxAlign.center,
        ),
    ];
    final List<_Relationship> relationships = <_Relationship>[
      const _Relationship('rIdStyles', _relStyles, 'styles.xml'),
    ];
    final Map<String, Uint8List> mediaParts = <String, Uint8List>{};
    final Set<String> mediaExtensions = <String>{};
    final Set<String> usedNames = <String>{};
    int nextRel = 1;
    int pictureNumber = 0;

    for (final DocxBlock block in blocks) {
      final DocxPicture? picture = block.picture;
      if (picture != null) {
        pictureNumber++;
        final String extension = picture.extension == 'jpg'
            ? 'jpeg'
            : picture.extension.toLowerCase();
        final String partName = 'image$pictureNumber.$extension';
        mediaParts['word/media/$partName'] = picture.bytes;
        mediaExtensions.add(extension);
        final String relId = 'rId${nextRel++}';
        relationships.add(_Relationship(relId, _relImage, 'media/$partName'));
        body.add(
          _pictureParagraph(
            relId: relId,
            number: pictureNumber,
            width: picture.width,
            height: picture.height,
          ),
        );
        if (block.spans.isNotEmpty) {
          body.add(
            _paragraph(DocxStyle.subtitle, block.spans, DocxAlign.center),
          );
        }
        continue;
      }

      final DocxAttachment? attachment = block.attachment;
      if (attachment != null) {
        final String base = _safePartName(
          _baseName(attachment.name.isEmpty ? 'media' : attachment.name),
        );
        String name = '$base.${attachment.extension}';
        int counter = 2;
        while (!usedNames.add(name)) {
          name = '$base-$counter.${attachment.extension}';
          counter++;
        }
        mediaParts['word/media/$name'] = attachment.bytes;
        mediaExtensions.add(attachment.extension);
        relationships.add(
          _Relationship('rId${nextRel++}', _relPackage, 'media/$name'),
        );
      }
      body.add(
        _paragraph(block.style, block.spans, block.align, block.marker),
      );
    }

    final Map<String, List<int>> parts = <String, List<int>>{
      '[Content_Types].xml': _utf8(
        _contentTypes(mediaExtensions.toSet()),
      ),
      '_rels/.rels': _utf8(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
      ),
      'word/document.xml': _utf8(_document(body)),
      'word/styles.xml': _utf8(_styles()),
      'word/_rels/document.xml.rels': _utf8(_documentRels(relationships)),
      for (final MapEntry<String, Uint8List> entry in mediaParts.entries)
        entry.key: entry.value,
    };

    final Archive archive = Archive();
    for (final MapEntry<String, List<int>> entry in parts.entries) {
      archive.addFile(
        ArchiveFile(entry.key, entry.value.length, entry.value),
      );
    }
    final List<int>? encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('ساخت فایل ورد ناموفق بود.');
    }
    return Uint8List.fromList(encoded);
  }

  // ------------------------------------------------------------- parts

  List<int> _utf8(String value) => utf8.encode(value);

  String _contentTypes(Set<String> mediaExtensions) {
    final StringBuffer defaults = StringBuffer()
      ..write(
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Default Extension="png" ContentType="image/png"/>'
        '<Default Extension="jpeg" ContentType="image/jpeg"/>'
        '<Default Extension="gif" ContentType="image/gif"/>'
        '<Default Extension="bmp" ContentType="image/bmp"/>',
      );
    for (final String extension in mediaExtensions) {
      if (extension == 'png' ||
          extension == 'jpeg' ||
          extension == 'gif' ||
          extension == 'bmp') {
        continue;
      }
      defaults.write(
        '<Default Extension="${_escape(extension)}" ContentType="${_mediaContentType(extension)}"/>',
      );
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '$defaults'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
        '</Types>';
  }

  String _mediaContentType(String extension) {
    const Map<String, String> types = <String, String>{
      'mp3': 'audio/mpeg',
      'm4a': 'audio/mp4',
      'aac': 'audio/aac',
      'wav': 'audio/wav',
      'ogg': 'audio/ogg',
      'opus': 'audio/ogg',
      'flac': 'audio/flac',
      'amr': 'audio/amr',
      'mp4': 'video/mp4',
      'm4v': 'video/mp4',
      'mov': 'video/quicktime',
      'webm': 'video/webm',
      'mkv': 'video/x-matroska',
      '3gp': 'video/3gpp',
      'avi': 'video/x-msvideo',
    };
    return types[extension.toLowerCase()] ?? 'application/octet-stream';
  }

  String _documentRels(List<_Relationship> relationships) {
    final StringBuffer buffer = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
    for (final _Relationship relationship in relationships) {
      buffer.write(
        '<Relationship Id="${relationship.id}" Type="${relationship.type}"'
        ' Target="${_escape(relationship.target)}"/>',
      );
    }
    buffer.write('</Relationships>');
    return buffer.toString();
  }

  String _document(List<String> body) {
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document'
        ' xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
        ' xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
        ' xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing"'
        ' xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"'
        ' xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<w:body>${body.join()}'
        '<w:sectPr>'
        '<w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134"'
        ' w:header="708" w:footer="708" w:gutter="0"/>'
        '<w:bidi/>'
        '</w:sectPr>'
        '</w:body></w:document>';
  }

  String _styles() {
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults>'
        '<w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Tahoma"/>'
        '<w:sz w:val="22"/><w:szCs w:val="22"/>'
        '<w:lang w:val="en-US" w:bidi="fa-IR"/>'
        '</w:rPr></w:rPrDefault>'
        '<w:pPrDefault><w:pPr>'
        '<w:spacing w:before="0" w:after="120" w:line="300" w:lineRule="auto"/>'
        '</w:pPr></w:pPrDefault>'
        '</w:docDefaults>'
        '</w:styles>';
  }

  // ---------------------------------------------------------- paragraphs

  String _paragraph(
    DocxStyle style,
    List<DocxSpan> spans,
    DocxAlign? align,
    [String? marker]
  ) {
    final String plain = <String>[
      if (marker != null) marker,
      for (final DocxSpan span in spans) span.text,
    ].join();
    final bool rtl = textFlowFor(plain) == TextFlow.rtl;
    final StringBuffer pPr = StringBuffer('<w:pPr>');
    if (rtl) pPr.write('<w:bidi/>');
    pPr.write('<w:jc w:val="${_jc(align, rtl)}"/>');
    pPr.write(_spacing(style));
    if (style == DocxStyle.listItem) {
      pPr.write(
        rtl
            ? '<w:ind w:right="420" w:hanging="420"/>'
            : '<w:ind w:left="420" w:hanging="420"/>',
      );
    } else if (style == DocxStyle.quote) {
      pPr.write(
        rtl ? '<w:ind w:right="420"/>' : '<w:ind w:left="420"/>',
      );
    }
    if (style == DocxStyle.heading1 ||
        style == DocxStyle.heading2 ||
        style == DocxStyle.heading3) {
      pPr.write('<w:outlineLvl w:val="${style.index - DocxStyle.heading1.index}"/>');
    }
    pPr.write('</w:pPr>');

    final StringBuffer runs = StringBuffer();
    if (marker != null) {
      runs.write(
        _run(
          DocxSpan(marker),
          style,
          rtl,
        ),
      );
    }
    for (final DocxSpan span in spans) {
      runs.write(_run(span, style, rtl));
    }
    return '<w:p>$pPr$runs</w:p>';
  }

  String _jc(DocxAlign? align, bool rtl) {
    switch (align) {
      case DocxAlign.center:
        return 'center';
      case DocxAlign.left:
        return 'left';
      case DocxAlign.right:
        return 'right';
      case null:
        return rtl ? 'right' : 'left';
    }
  }

  String _spacing(DocxStyle style) {
    switch (style) {
      case DocxStyle.title:
        return '<w:spacing w:before="0" w:after="120" w:line="360" w:lineRule="auto"/>';
      case DocxStyle.subtitle:
        return '<w:spacing w:before="0" w:after="240" w:line="240" w:lineRule="auto"/>';
      case DocxStyle.heading1:
        return '<w:spacing w:before="280" w:after="120" w:line="300" w:lineRule="auto"/>';
      case DocxStyle.heading2:
        return '<w:spacing w:before="240" w:after="100" w:line="300" w:lineRule="auto"/>';
      case DocxStyle.heading3:
        return '<w:spacing w:before="200" w:after="80" w:line="300" w:lineRule="auto"/>';
      case DocxStyle.quote:
      case DocxStyle.listItem:
      case DocxStyle.body:
        return '<w:spacing w:before="0" w:after="120" w:line="300" w:lineRule="auto"/>';
    }
  }

  int _halfPoints(DocxStyle style) {
    switch (style) {
      case DocxStyle.title:
        return 44;
      case DocxStyle.subtitle:
        return 18;
      case DocxStyle.heading1:
        return 36;
      case DocxStyle.heading2:
        return 30;
      case DocxStyle.heading3:
        return 26;
      case DocxStyle.quote:
      case DocxStyle.listItem:
      case DocxStyle.body:
        return 22;
    }
  }

  String _run(DocxSpan span, DocxStyle style, bool paragraphRtl) {
    final StringBuffer rPr = StringBuffer();
    rPr.write('<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Tahoma"/>');
    if (span.bold) rPr.write('<w:b/><w:bCs/>');
    if (span.italic) rPr.write('<w:i/><w:iCs/>');
    if (span.strike) rPr.write('<w:strike/>');
    if (span.underline) rPr.write('<w:u w:val="single"/>');
    if (span.color != null) {
      rPr.write('<w:color w:val="${_hex(span.color!)}"/>');
    }
    if (span.highlight != null) {
      rPr.write(
        '<w:shd w:val="clear" w:color="auto" w:fill="${_hex(span.highlight!)}"/>',
      );
    }
    final int size = _halfPoints(style);
    rPr.write('<w:sz w:val="$size"/><w:szCs w:val="$size"/>');
    // Each run keeps the direction of its own text so mixed Persian and
    // English stay in the order the writer typed them.
    final bool rtl = span.text.trim().isEmpty
        ? paragraphRtl
        : textFlowFor(span.text) == TextFlow.rtl;
    if (rtl) rPr.write('<w:rtl/><w:lang w:bidi="fa-IR"/>');

    final List<String> lines = span.text.split('\n');
    final StringBuffer content = StringBuffer();
    for (int i = 0; i < lines.length; i++) {
      if (i > 0) content.write('<w:br/>');
      content.write('<w:t xml:space="preserve">${_escape(lines[i])}</w:t>');
    }
    if (content.isEmpty) content.write('<w:t xml:space="preserve"></w:t>');
    return '<w:r><w:rPr>$rPr</w:rPr>$content</w:r>';
  }

  String _pictureParagraph({
    required String relId,
    required int number,
    required int width,
    required int height,
  }) {
    final int safeWidth = width > 0 ? width : 1200;
    final int safeHeight = height > 0 ? height : 900;
    final double ratio = safeWidth / safeHeight;
    int cx = _maxWidthEmu;
    int cy = (_maxWidthEmu / ratio).round();
    if (cy > _maxHeightEmu) {
      cy = _maxHeightEmu;
      cx = (_maxHeightEmu * ratio).round();
    }
    return '<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:drawing>'
        '<wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/>'
        '<wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '<wp:docPr id="$number" name="Picture $number"/>'
        '<wp:cNvGraphicFramePr><a:graphicFrameLocks noChangeAspect="1"/></wp:cNvGraphicFramePr>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic>'
        '<pic:nvPicPr><pic:cNvPr id="$number" name="image$number"/>'
        '<pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="$relId"/>'
        '<a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
        '</pic:pic></a:graphicData></a:graphic>'
        '</wp:inline></w:drawing></w:r></w:p>';
  }

  // ------------------------------------------------------------- helpers

  String _hex(int argb) => (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  /// Drops the extension of a file name; the writer appends its own.
  String _baseName(String name) {
    final int dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return name;
    return name.substring(0, dot);
  }

  String _safePartName(String value) {
    final String cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final String base = cleaned.isEmpty ? 'media' : cleaned;
    return base.length > 60 ? base.substring(0, 60) : base;
  }

  String _escape(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}
