# rgss_compat.rb: PortalOS preload script for mkxp-z.
#
# RPG Maker XP ran Ruby 1.8, where a regex could match UTF-8 byte by byte:
#   /(?:\xef\xbc[\x90-\x99])/   (the full-width digits)
#   /[^"\x00-\x1f\x7f-\x9f]/
# Ruby 3 rejects these as invalid multibyte escapes, and the game stops with
# a SyntaxError (older Pokemon Essentials games such as Uranium). Scripts that
# do not compile for this reason get those escapes rewritten as the Unicode
# escapes they meant, before mkxp-z runs them.

module PortalCompat
  HEX = '\\\\x([0-9a-fA-F]{2})'.b

  # Bytes of one UTF-8 character -> code point (nil if not a whole character).
  def self.utf8_cp(bytes)
    s = bytes.pack('C*').force_encoding('UTF-8')
    s.valid_encoding? && s.length == 1 ? s.ord : nil
  end

  def self.u(cp)
    format('\\u{%x}', cp)
  end

  def self.fix(src)
    # Byte-wise: some scripts hold bytes that are not valid UTF-8.
    out = src.b
    # Lead bytes + a class of last bytes: \xef\xbc[\x90-\x99] -> [\u{ff10}-\u{ff19}]
    out.gsub!(/((?:#{HEX})+)\[#{HEX}-#{HEX}\]/o) do |m|
      lead = m.scan(/\\x([0-9a-fA-F]{2})/).flatten.map { |h| h.to_i(16) }
      lo = lead[-2]
      hi = lead[-1]
      lead = lead[0..-3]
      a = utf8_cp(lead + [lo])
      b = utf8_cp(lead + [hi])
      a && b ? "[#{u(a)}-#{u(b)}]" : m
    end
    # Whole characters written as bytes: \xe2\x80\x99 -> \u{2019}
    out.gsub!(/(?:\\x[cCdDeEfF][0-9a-fA-F])(?:\\x[89abAB][0-9a-fA-F]){1,3}/) do |m|
      cp = utf8_cp(m.scan(/\\x([0-9a-fA-F]{2})/).flatten.map { |h| h.to_i(16) })
      cp ? u(cp) : m
    end
    # Ranges of single high bytes (Latin-1 / C1 controls): \x7f-\x9f -> \u{7f}-\u{9f}
    out.gsub!(/\\x([0-9a-fA-F]{2})-\\x([0-9a-fA-F]{2})/) do |m|
      a = $1.to_i(16)
      b = $2.to_i(16)
      a >= 0x80 || b >= 0x80 ? "#{u(a)}-#{u(b)}" : m
    end
    out.force_encoding(src.encoding)
  end

  # The lines a SyntaxError names for invalid multibyte escapes.
  def self.bad_lines(src, name)
    return [] unless src.b =~ /\\x[89a-fA-F][0-9a-fA-F]/n
    RubyVM::InstructionSequence.compile(src, name)
    []
  rescue SyntaxError => e
    e.message.scan(/^#{Regexp.escape(name)}:(\d+): (.*)$/).select { |_, msg| msg.include?('multibyte') }
     .map { |n, _| n.to_i }.uniq
  end

  # Only the lines Ruby rejects are rewritten (regexes with /n stay as they are).
  def self.fix_script(src, name)
    10.times do
      lines = bad_lines(src, name)
      return src if lines.empty?
      rows = src.b.lines
      changed = false
      lines.each do |n|
        next unless rows[n - 1]
        fixed = fix(rows[n - 1]).b
        changed ||= fixed != rows[n - 1]
        rows[n - 1] = fixed
      end
      return src unless changed
      src = rows.join.force_encoding(src.encoding)
    end
    src
  end

  def self.apply(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      name = format('%03d:%s', i, s[1].to_s)
      fixed = fix_script(s[3], name)
      next if fixed.equal?(s[3]) || fixed == s[3]
      s[3] = fixed
      STDOUT.puts("[rgss_compat] rewrote Ruby 1.8 byte escapes in #{name}")
    end
    STDOUT.flush
  end
end

PortalCompat.apply($RGSS_SCRIPTS) if defined?($RGSS_SCRIPTS) && $RGSS_SCRIPTS.is_a?(Array)
