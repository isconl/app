/// BI26122683: the short form of a section element in standard 5.0.0, `+essentials Key Points:`. The reader did not know
/// it and printed the marker as it stands, so the header was plain text. Only the known section ids are read this way.
final _plusSection = RegExp(r'^\+(pitfalls|essentials|check|expert|model|scenarios)\s+([^:]{1,80}?):\s*(.*)$');

/// The same line in the long form every reader here already understands; any other line comes back unchanged.
String longSectionMarker(String line) {
  if (!line.startsWith('+')) return line;
  final m = _plusSection.firstMatch(line);
  return m == null ? line : '**{${m.group(1)}} ${m.group(2)}:** ${m.group(3)}'.trimRight();
}
