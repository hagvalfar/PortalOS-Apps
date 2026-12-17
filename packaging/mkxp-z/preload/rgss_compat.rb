# rgss_compat.rb: PortalOS preload script for mkxp-z.
#
# RPG Maker XP ran Ruby 1.8, where strings were bytes and regexes matched
# UTF-8 byte by byte:
#   HanZi = /(?:\xe4[\xb8-\xbf][\x80-\xbf]|[\xe5-\xe8][\x80-\xbf][\x80-\xbf])/n
#   FullWidthNumber = /(?:\xef\xbc[\x90-\x99])/
# mkxp-z runs Ruby 3 with UTF-8 strings: such regexes are syntax errors, or
# they clash with UTF-8 regexes they are combined with (older Pokemon
# Essentials games such as Uranium). In the scripts that have them, every
# UTF-8 character written as bytes becomes the Unicode class it stands for
# (\xe4[\xb8-\xbf][\x80-\xbf] -> [\u{4e00}-\u{4fff}]) and the byte flag /n
# goes; regexes built from those lose /n too.

module PortalCompat
  HEXB = /\\x([0-9a-fA-F]{2})/n

  # One byte atom at s[i]: \xHH or a class of them ([\x80-\xbf], [\x99\x9d]).
  # Returns [bytes, next index] or nil.
  def self.atom(s, i)
    if s[i, 2] == '\\x' && s[i + 2, 2] =~ /\A[0-9a-fA-F]{2}\z/n
      return [[s[i + 2, 2].to_i(16)], i + 4]
    end
    return nil unless s[i] == '['
    j = i + 1
    bytes = []
    while j < s.size && s[j] != ']'
      return nil unless s[j, 2] == '\\x' && s[j + 2, 2] =~ /\A[0-9a-fA-F]{2}\z/n
      a = s[j + 2, 2].to_i(16)
      j += 4
      if s[j] == '-' && s[j + 1, 2] == '\\x' && s[j + 3, 2] =~ /\A[0-9a-fA-F]{2}\z/n
        b = s[j + 3, 2].to_i(16)
        j += 5
        bytes.concat((a..b).to_a)
      else
        bytes << a
      end
    end
    return nil if bytes.empty? || s[j] != ']'
    [bytes, j + 1]
  end

  def self.seq_len(lead)
    return 2 if lead >= 0xc2 && lead <= 0xdf
    return 3 if lead >= 0xe0 && lead <= 0xef
    return 4 if lead >= 0xf0 && lead <= 0xf4
    nil
  end

  # A run of atoms that spells whole UTF-8 characters, from i on (after the
  # atoms in prefix). Returns [codepoints, next index] or nil.
  def self.char_set(s, i, prefix = [])
    atoms = prefix.dup
    j = i
    if atoms.empty?
      first = atom(s, j)
      return nil unless first
      atoms << first[0]
      j = first[1]
    end
    lens = atoms[0].map { |b| seq_len(b) }.uniq
    return nil unless lens.size == 1 && lens[0]
    need = lens[0]
    while atoms.size < need
      a = atom(s, j)
      break unless a
      return nil unless a[0].all? { |b| b >= 0x80 && b <= 0xbf }
      atoms << a[0]
      j = a[1]
    end
    if atoms.size < need
      # lead (+ some continuation bytes) followed by (?:alt|alt): one set
      return nil unless s[j, 3] == '(?:'
      cps = []
      k = j + 3
      loop do
        part = char_set(s, k, atoms)
        return nil unless part
        cps.concat(part[0])
        k = part[1]
        if s[k] == '|'
          k += 1
        elsif s[k] == ')'
          return [cps, k + 1]
        else
          return nil
        end
      end
    end
    cps = [[]]
    atoms.each { |bs| cps = cps.product(bs).map { |x, b| x + [b] } }
    cps = cps.map do |bs|
      c = bs.pack('C*').force_encoding('UTF-8')
      c.valid_encoding? && c.length == 1 ? c.ord : nil
    end.compact
    return nil if cps.empty?
    [cps, j]
  end

  def self.u(cp)
    format('\\u{%x}', cp)
  end

  def self.unicode_class(cps)
    cps = cps.uniq.sort
    return u(cps[0]) if cps.size == 1
    ranges = []
    cps.each do |c|
      if ranges.last && ranges.last[1] + 1 == c
        ranges.last[1] = c
      else
        ranges << [c, c]
      end
    end
    '[' + ranges.map { |a, b| a == b ? u(a) : "#{u(a)}-#{u(b)}" }.join + ']'
  end

  # The body of one regex literal, bytes -> Unicode.
  def self.convert_body(body)
    out = +''
    i = 0
    while i < body.size
      if body[i] == '\\' && body[i + 1] != 'x'
        out << body[i, 2]
        i += 2
        next
      end
      set = char_set(body, i)
      if set
        out << unicode_class(set[0])
        i = set[1]
        next
      end
      # A lone high byte (\x7f-\x9f in a class): its Latin-1 meaning.
      if body[i, 2] == '\\x' && body[i + 2, 2] =~ /\A[0-9a-fA-F]{2}\z/n && body[i + 2, 2].to_i(16) >= 0x80
        out << u(body[i + 2, 2].to_i(16))
        i += 4
        next
      end
      out << body[i]
      i += 1
    end
    out
  end

  REGEX = %r{(?<pre>(?:^|[=(,\[!~|&?:;\{]|\bwhen|\bif|\bunless|\breturn|\band|\bor|\bnot)\s*)/(?<body>(?:[^/\\\n]|\\.)+)/(?<flags>[imxnoesu]*)}n

  def self.high_escapes?(body)
    body.scan(HEXB).any? { |h| h[0].to_i(16) >= 0x80 }
  end

  # Byte escapes that Ruby 3 still takes (whole characters, no /n) stay.
  def self.byte_regex?(body, flags)
    return false unless high_escapes?(body)
    return true if flags.include?('n')
    RubyVM::InstructionSequence.compile("/#{body}/#{flags}".force_encoding('UTF-8'))
    false
  rescue SyntaxError
    true
  end

  # Byte regexes -> Unicode; /n dropped where the regex is built from others
  # (#{...}), which may be Unicode now. Returns [new source, changed lines].
  def self.convert(src)
    changed = []
    lines = src.b.lines.map.with_index do |line, n|
      new_line = line.gsub(REGEX) do
        m = Regexp.last_match
        body = m[:body]
        flags = m[:flags]
        if byte_regex?(body, flags)
          body = convert_body(body)
          flags = flags.delete('n')
        elsif flags.include?('n') && body.include?('#{')
          flags = flags.delete('n')
        end
        "#{m[:pre]}/#{body}/#{flags}"
      end
      changed << n + 1 if new_line != line
      new_line
    end
    [lines.join.force_encoding(src.encoding), changed]
  end

  def self.apply(scripts)
    texts = scripts.map { |s| s.is_a?(Array) && s[3].is_a?(String) ? s[3] : nil }
    # Only games that match UTF-8 byte by byte are touched.
    return unless texts.any? { |t| t && t.b =~ %r{/[^/\n]*\\x[89a-fA-F][0-9a-fA-F][^/\n]*/}n }
    scripts.each_with_index do |s, i|
      t = texts[i]
      next unless t
      fixed, lines = convert(t)
      next if lines.empty?
      s[3] = fixed
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: Ruby 1.8 byte regexes -> Unicode (lines #{lines.join(', ')})")
    end
    STDOUT.flush
  end
end

# Ruby 1.8 methods that later Ruby dropped and RPG Maker XP games still call.
# Old Pokemon Essentials guards its bitmap cache with Thread.critical: without
# it every picture fails to load and windows end up without a skin.
class Thread
  class << self
    def critical; @portal_critical || false; end unless method_defined?(:critical)
    def critical=(v); @portal_critical = v; end unless method_defined?(:critical=)
  end
end

class Array
  # Ruby 1.8: number of non-nil elements.
  def nitems; count { |x| !x.nil? }; end unless method_defined?(:nitems)
end

module PortalCompat
  # ENV["TEMP"]+"\\name": a Windows path separator; on Linux that would be a
  # file in / instead of in the temp folder.
  TEMP_PATH = /(ENV\[["'](?:TEMP|TMP)["']\]\s*\+\s*["'])\\\\/n

  def self.fix_temp_paths(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t =~ TEMP_PATH
      s[3] = t.gsub(TEMP_PATH) { "#{$1}/" }.force_encoding(s[3].encoding)
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: TEMP paths use /")
    end
    STDOUT.flush
  end
end

if defined?($RGSS_SCRIPTS) && $RGSS_SCRIPTS.is_a?(Array)
  PortalCompat.apply($RGSS_SCRIPTS)
  PortalCompat.fix_temp_paths($RGSS_SCRIPTS)
end
