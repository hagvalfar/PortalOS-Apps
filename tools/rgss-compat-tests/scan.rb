require 'zlib'
scripts = Marshal.load(File.binread(ARGV[0]))
pats = {
  'read(n)[i]'   => /\.read\(\s*\d+\s*\)\s*\[\s*-?\d+\s*\]/,
  'getc'         => /\bgetc\b/,
  '[i]==0xNN'    => /\[\s*[\w@+\-]+\s*\]\s*[!=]=\s*0x\h+/,
  '[i]==NUM'     => /\w\[\s*[\w@+\-]+\s*\]\s*[!=]=\s*\d+\b/,
  '[i] op num'   => /\w\[\s*[\w@+\-]+\s*\]\s*(?:[<>]=?|&|\||\^|<<|>>)\s*(?:0x\h+|\d+)\b/,
  '?c literal'   => /(?<![\w?])\?[A-Za-z0-9](?![\w?:])/,
  '.chr'         => /\]\.chr\b/,
}
scripts.each_with_index do |s, i|
  src = Zlib::Inflate.inflate(s[2]).force_encoding('BINARY') rescue next
  src.each_line.with_index(1) do |l, n|
    next if l =~ /^\s*#/
    pats.each { |k, re| puts format('%03d:%-28s %5d [%s] %s', i, s[1][0,28], n, k, l.strip[0,140]) if l =~ re }
  end
end
