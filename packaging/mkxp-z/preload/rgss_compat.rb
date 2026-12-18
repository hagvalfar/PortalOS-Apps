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


# Games that read keys through Win32API (GetAsyncKeyState, as old Pokemon
# Essentials does) instead of RGSS Input:
# - they only take keys while their window is in front (GetForegroundWindow
#   and GetWindowThreadProcessId against GetCurrentThreadId): mkxp-z's
#   win32_wrap answers 0 there, so no key ever counted;
# - win32_wrap reads the keyboard only: the handheld's buttons are a gamepad.
#   Keys now also count when the RGSS button they stand for is pressed, read
#   with mkxp-z's own Input.press? (the game replaces Input.press?);
# - they replace Input.update, so mkxp-z's never runs and its key state stays
#   frozen: Graphics.update now runs it, once the game reads keys that way and
#   only in frames where the game did not call it.
if defined?(Win32API_Impl) && defined?(common_keystate)
  module PortalInput
    WINDOW = 42 # win32_wrap's FindWindowA("RGSS Player") handle
    PRESS = Input.method(:press?)
    UPDATE = Input.method(:update)
    # RGSS buttons as Windows virtual keys: the first key of each button in
    # Essentials' Input.buttonToKey. One key per button: a game that reads
    # several keys for one button (C, Enter, Space) would see the later ones
    # pressed one frame late and trigger twice.
    VK = {
      0x28 => 2, 0x25 => 4, 0x27 => 6, 0x26 => 8, # arrows
      0x5A => 11, 0x58 => 12, 0x43 => 13,         # A B C: Z X C
      0x41 => 14, 0x53 => 15, 0x44 => 16,         # X Y Z: A S D
      0x51 => 17, 0x57 => 18,                     # L R: Q W
      0x74 => 25                                  # F5
    }
    # The game's own key for each button wins over VK: Uranium maps L/R to
    # Page Up/Down and lets the player change keys (PSystem_SetControls).
    BUTTONS = [2, 4, 6, 8, 11, 12, 13, 14, 15, 16, 17, 18, 25]
    # Buttons mkxp-z leaves unbound on a gamepad: START opens the menu
    # (B, as RPG Maker's map scene does), SELECT is F5 (Essentials:
    # registered items, Uranium: key items and skipping cut scenes).
    # MENU stays with PortalOS, which ends the game with it.
    EXTRA = { 12 => :START, 25 => :BACK }
    CONTROLLER = defined?(::Input::Controller) && ::Input::Controller.respond_to?(:pressex?) ? ::Input::Controller : nil
    @polled = false
    @updated = false
    @map = nil
    @map_age = 0
    class << self
      attr_accessor :polled, :updated, :keyboard_only
    end

    # vkey -> button, from the game's Input.buttonToKey (first key of each
    # button), rebuilt every 30 frames so changed controls take effect.
    def self.map
      if @map.nil? || @map_age >= 30
        @map_age = 0
        m = {}
        if ::Input.respond_to?(:buttonToKey)
          BUTTONS.each do |b|
            k = (::Input.buttonToKey(b) rescue nil)
            k = k.first if k.is_a?(Array)
            m[k] ||= b if k.is_a?(Integer) && k > 0
          end
        end
        VK.each { |k, b| m[k] ||= b unless m.value?(b) }
        @map = m
      end
      @map
    end

    def self.tick
      @map_age += 1
    end

    def self.button_pressed?(b)
      return true if PRESS.call(b)
      x = EXTRA[b]
      x && CONTROLLER && (CONTROLLER.pressex?(x) rescue false)
    end

    def self.pad(vkey)
      return false if @keyboard_only
      b = map[vkey]
      b && button_pressed?(b)
    end
  end

  module Input
    class << self
      def update
        PortalInput.updated = true
        PortalInput::UPDATE.call
      end
    end
  end

  module Graphics
    class << self
      alias_method :portal_input_graphics_update, :update
      def update
        portal_input_graphics_update
        PortalInput::UPDATE.call if PortalInput.polled && !PortalInput.updated
        PortalInput.updated = false
        PortalInput.tick
      end
    end
  end

  alias portal_keyboard_keystate common_keystate
  def common_keystate(vkey)
    PortalInput.polled = true
    return 1 if PortalInput.pad(vkey)
    portal_keyboard_keystate(vkey)
  end

  module Win32API_Impl
    module User32
      class GetForegroundWindow
        def call(args); PortalInput::WINDOW; end
      end
      class GetActiveWindow
        def call(args); PortalInput::WINDOW; end
      end
      class GetWindowThreadProcessId
        def call(args)
          args[1].setbyte(0, 1) if args[1].is_a?(String) && args[1].bytesize >= 4
          1
        end
      end
      # Typed text: the keyboard only, or a gamepad button would type letters.
      class GetKeyboardState
        alias_method :portal_call, :call
        def call(args)
          PortalInput.keyboard_only = true
          portal_call(args)
        ensure
          PortalInput.keyboard_only = false
        end
      end
    end
    module Kernel32
      class GetCurrentThreadId
        def call(args); 1; end
      end
    end
  end
end

# Marshal.load from a game's own string stream (Essentials' StringInput has
# getc and read but no working getbyte, which Ruby 1.9+ needs): read through an
# adapter over its string and leave the stream after the loaded object.
module PortalCompat
  class MarshalPort
    attr_reader :pos
    def initialize(str, pos); @str = str; @pos = pos; end
    def getbyte
      b = @str.getbyte(@pos)
      @pos += 1 if b
      b
    end
    def read(n)
      r = @str.byteslice(@pos, n)
      @pos += r.bytesize if r
      r
    end
  end

  # Essentials' StringInput subclasses IO without opening one: its inherited
  # IO#getbyte raises "uninitialized stream".
  def self.string_stream?(port)
    !port.is_a?(String) && port.respond_to?(:string) &&
      port.respond_to?(:pos) && port.respond_to?(:pos=) && port.string.is_a?(String)
  end
end

module Marshal
  class << self
    alias_method :portal_marshal_load, :load
    def load(port, *args, **kw)
      return portal_marshal_load(port, *args, **kw) unless PortalCompat.string_stream?(port)
      adapter = PortalCompat::MarshalPort.new(port.string.b, port.pos)
      obj = portal_marshal_load(adapter, *args, **kw)
      port.pos = adapter.pos
      obj
    end
  end
end

# Windows DLLs the scripts load by name:
# - names with spaces ("RGSS Linker.dll") made win32_wrap fail with NameError;
# - RGSS Linker loads native Ruby extensions such as RGSS FmodEx.dll; it now
#   reports success, and the FmodEx audio script below keeps RGSS Audio.
if defined?(Win32API_Impl)
  module Win32API_Impl
    class << self
      def const_defined?(name, *args)
        super(name.to_s.delete(" "), *args)
      rescue NameError
        false
      end

      def const_get(name, *args)
        super(name.to_s.delete(" "), *args)
      end
    end

    module RGSSLinker
      class RGSSLinker_Initialize
        def call(args); 1; end
      end
    end
  end
end

module PortalCompat
  # The FmodEx audio rewrite (Community Script Project) needs the native
  # FmodEx extension. Without it, its Audio methods fall back to the RGSS
  # ones they saved, with the game's volume settings still applied.
  def self.fix_fmodex(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t.include?('load_module("RGSS FmodEx.dll"')
      t = t.sub(/^(\s*)::FmodEx\.init\([^)]*\)/) { "#{$1}# PortalOS: no FmodEx" }
      t = t.sub(/^(\s*)@library\s*=\s*::FmodEx\b/) { "#{$1}@library = nil # PortalOS: RGSS Audio" }
      s[3] = t.force_encoding(s[3].encoding)
      Object.const_set(:FmodEx, Module.new) unless Object.const_defined?(:FmodEx)
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: FmodEx -> RGSS Audio")
    end
    STDOUT.flush
  end
end

module PortalCompat
  # Essentials' StringInput#getc returns @string[@pos]: a byte as Integer in
  # Ruby 1.8, a one-character String now. Its each_byte, and so fgetb, fgetw
  # and every read of the game data (dexdata, ...) are built on it. After
  # the script that defines it, getc returns the byte again.
  STRINGINPUT_GETC = <<~'RUBY'

    class StringInput # PortalOS: Ruby 1.8 getc
      def getc
        raise IOError, 'closed stream' if @closed
        ch = @string.getbyte(@pos)
        @pos += 1
        @pos += 1 if @pos == @string.bytesize
        ch
      end
    end
  RUBY

  def self.fix_stringinput(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t =~ /^class StringInput\b/ && t =~ /^\s*ch\s*=\s*@string\[@pos\]\s*$/
      s[3] = (t + STRINGINPUT_GETC).force_encoding(s[3].encoding)
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: StringInput#getc returns bytes")
    end
    STDOUT.flush
  end
end

module PortalCompat
  # Pokemon Essentials for RPG Maker XP draws DEFAULTSCREENWIDTH x
  # DEFAULTSCREENHEIGHT (512x384) into RGSS's fixed 640x480 screen and, on
  # Windows, shrinks the window to it; its Graphics.width/height report that
  # size. mkxp-z showed the whole 640x480 screen: the game small in a corner.
  # After the script that sets those constants, the screen gets their size.
  RESIZE_SCREEN = ::Graphics.method(:resize_screen) if defined?(::Graphics) && ::Graphics.respond_to?(:resize_screen)

  def self.essentials_screen(w, h)
    return unless defined?(RESIZE_SCREEN) && w.is_a?(Numeric) && h.is_a?(Numeric)
    return unless w.between?(160, 1920) && h.between?(120, 1080)
    RESIZE_SCREEN.call(w.to_i, h.to_i)
    STDOUT.puts("[rgss_compat] Essentials screen #{w.to_i}x#{h.to_i}")
    STDOUT.flush
  end

  def self.fix_essentials_screen(scripts)
    texts = scripts.map { |s| s.is_a?(Array) && s[3].is_a?(String) ? s[3].b : "" }
    return unless texts.any? { |t| t.include?("alias oldresizescreen resize_screen") }
    i = texts.index { |t| t =~ /^\s*DEFAULTSCREENWIDTH\s*=/ && t =~ /^\s*DEFAULTSCREENHEIGHT\s*=/ }
    return unless i
    s = scripts[i]
    s[3] = (texts[i] + "\nPortalCompat.essentials_screen(DEFAULTSCREENWIDTH, DEFAULTSCREENHEIGHT) if defined?(PortalCompat) # PortalOS\n").force_encoding(s[3].encoding)
  end
end

module PortalCompat
  # Ruby 1.8: String#[] with one index returned the byte as Integer; now it
  # is a one-character String. Code that reads bytes that way (Essentials'
  # AudioUtilities: file.read(1)[0], rstr[0]==0xFB, rstr[1]>>4; BOM checks
  # line[0]==0xEF) failed with NoMethodError or never matched.
  # - x.read(N)[I]: read returns a String (or nil), so getbyte(I).
  # - name[N] before ==/!= 0xHH, >> n, << n or & n: PortalCompat.byte, which
  #   returns the byte only for a String and leaves arrays and the rest as
  #   they were.
  READ_INDEX = /\.read\(\s*(\d+)\s*\)\[\s*(\d+)\s*\]/n
  NAME_INDEX = /(?<![\w.@$:])([@$]?[a-z_]\w*)\[\s*(\d+)\s*\](?=\s*(?:[!=]=\s*0x\h+\b|>>\s*\d|<<\s*\d|&\s*(?:0x\h+|\d)))/n

  def self.byte(x, i)
    x.is_a?(String) ? x.getbyte(i) : x[i]
  end

  def self.fix_byte_index(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t =~ READ_INDEX || t =~ NAME_INDEX
      lines = []
      out = t.lines.each_with_index.map do |l, n|
        next l if l =~ /\A\s*#/
        m = l.gsub(READ_INDEX) { ".read(#{$1}).getbyte(#{$2})" }
        m = m.gsub(NAME_INDEX) { "PortalCompat.byte(#{$1}, #{$2})" }
        lines << n + 1 if m != l
        m
      end
      next if lines.empty?
      s[3] = out.join.force_encoding(s[3].encoding)
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: Ruby 1.8 byte index (lines #{lines.join(', ')})")
    end
    STDOUT.flush
  end
end

module PortalCompat
  # Pokemon Essentials games may name things through the PC keyboard
  # (USEKEYBOARDTEXTENTRY = true: type, ENTER to confirm, ESC to cancel).
  # A handheld has no keyboard: its buttons stand for C, X and Z, so they
  # typed those letters and the entry could never be left. Essentials' own
  # on-screen keyboard (PokemonEntryScene2) works with the buttons alone.
  KEYBOARD_ENTRY = /^(\s*USEKEYBOARDTEXTENTRY\s*=\s*)true\b/n

  def self.fix_keyboard_entry(scripts)
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t =~ KEYBOARD_ENTRY
      s[3] = t.sub(KEYBOARD_ENTRY) { "#{$1}false # PortalOS: on-screen keyboard" }.force_encoding(s[3].encoding)
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: text entry with the on-screen keyboard")
    end
    STDOUT.flush
  end
end

module PortalCompat
  # Ruby 1.8's Kernel#proc made a lambda: `return` in proc { } left the
  # block. Since 1.9 it leaves the method around it; Essentials' handlers
  # (Events.onAction += proc { |sender, e| return if ... }) are made at the
  # top level, so the return raised LocalJumpError (Uranium: talking to the
  # first NPC, PField_HiddenMoves). A `return` whose scope is a proc { } or
  # Proc.new { } block itself becomes `next`, which leaves the block with
  # the same value. A return in a block nested inside the proc is only
  # logged: there `next` would leave the inner block alone.
  # The scripts are parsed with Ripper (built into mkxp-z's Ruby).
  begin
    require "ripper"
  rescue LoadError
    begin; require "ripper.so"; rescue LoadError; end
  end

  if defined?(::Ripper) && ::Ripper.const_defined?(:PARSER_EVENT_TABLE)
    class ProcReturnParser < ::Ripper
      PARSER_EVENT_TABLE.each_key { |ev| define_method("on_#{ev}") { |*a| [ev, *a] } }
      SCANNER_EVENT_TABLE.each_key { |ev| define_method("on_#{ev}") { |t| [:"@#{ev}", t, [lineno, column]] } }

      def initialize(*a)
        super
        @returns = []
      end

      # The return keyword's position goes to the return node.
      def on_kw(t)
        @returns << [lineno, column] if t == "return"
        [:@kw, t, [lineno, column]]
      end

      def on_symbol(t)
        @returns.delete(t[2]) if t.is_a?(Array) && t[0] == :@kw && t[1] == "return"
        [:symbol, t]
      end

      def on_return(a); [:return, a, @returns.pop]; end
      def on_return0; [:return0, @returns.pop]; end
    end
  end

  PROC_NAMES = %w[proc Proc.new].freeze

  def self.block_name(call)
    call = call[1] if call[0] == :method_add_arg
    case call[0]
    when :fcall, :vcall then call[1][1]
    when :call
      r = call[1]; m = call[3]
      "Proc.new" if r.is_a?(Array) && r[0] == :var_ref && r[1][1] == "Proc" && m.is_a?(Array) && m[1] == "new"
    end
  end

  # [line, column] of each return to rewrite, and the number left alone.
  def self.proc_returns(tree)
    found = []
    nested = 0
    walk = lambda do |n, st|
      return unless n.is_a?(Array)
      case n[0]
      when :method_add_block
        walk.(n[1], st)
        walk.(n[2], st + [PROC_NAMES.include?(block_name(n[1])) ? :proc : :block])
        return
      when :def, :defs then walk.(n.last, st + [:def]); return
      when :lambda then walk.(n[2], st + [:lambda]); return
      when :return, :return0
        k = st.rindex { |x| x != :block }
        if k && st[k] == :proc
          pos = n.last
          if k == st.size - 1 && pos.is_a?(Array) then found << pos else nested += 1 end
        end
      end
      n.each { |c| walk.(c, st) }
    end
    walk.(tree, [])
    [found, nested]
  end

  def self.fix_proc_return(scripts)
    return unless defined?(ProcReturnParser)
    t0 = Time.now
    total = 0
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t =~ /\breturn\b/ && t =~ /\bproc\b|Proc\.new/
      tree = (ProcReturnParser.new(t, "#{i}").parse rescue nil)
      next unless tree
      found, nested = proc_returns(tree)
      next if found.empty? && nested.zero?
      lines = t.lines
      done = []
      found.sort.reverse_each do |ln, col|
        l = lines[ln - 1]
        next unless l && l.byteslice(col, 6) == "return"
        lines[ln - 1] = l.byteslice(0, col) + "next" + l.byteslice(col + 6..-1)
        done << ln
      end
      s[3] = lines.join.force_encoding(s[3].encoding) unless done.empty?
      total += done.size
      msg = "#{done.size} return in proc -> next"
      msg += " (lines #{done.sort.uniq.join(', ')})" unless done.empty?
      msg += "; #{nested} in nested blocks left as they are" if nested > 0
      STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: #{msg}")
    end
    STDOUT.puts("[rgss_compat] proc returns: #{total} in #{(Time.now - t0).round(2)} s") if total > 0
    STDOUT.flush
  end
end

module PortalCompat
  # Windows finds files whatever the case of their names; Linux does not.
  # mkxp-z's path cache covers Bitmap.new and Audio, but not load_data,
  # FileTest or File.open, which Essentials uses to check that a graphic
  # exists (pbResolveBitmap). Uranium's speech bubble asks for
  # "Graphics/windowskins/frlgtextskin" (the folder is "Windowskins"):
  # the lookup failed, SpriteWindow#setSkin had already disposed the old
  # skin, and the dialog showed its text and pointer without the bubble.
  # When a path is not found as written, the same path is looked up again
  # ignoring case, one folder at a time. Folder listings are cached; a miss
  # reads a folder again only when its modification time changed (games ask
  # for missing files all the time: rereading Graphics/Characters on every
  # miss brought Uranium down to 6 FPS on the SD card).
  @ci_dirs = {}

  def self.ci_mtime(dir)
    File.stat(dir).mtime
  rescue SystemCallError, ArgumentError
    nil
  end

  def self.ci_entries(dir, fresh = false)
    c = @ci_dirs[dir]
    if c
      return c[1] unless fresh
      m = ci_mtime(dir)
      return c[1] if m && m == c[0]
    end
    m ||= ci_mtime(dir)
    h = begin
      t = {}
      Dir.children(dir).each { |e| t[e.downcase] ||= e }
      t
    rescue SystemCallError, ArgumentError
      nil
    end
    @ci_dirs[dir] = [m, h]
    h
  end

  # The existing path that matches +path+ ignoring case, or nil.
  def self.ci_path(path)
    return nil unless path.is_a?(String) && !path.empty?
    p = path.tr("\\", "/")
    abs = p.start_with?("/")
    dir = abs ? "/" : "."
    out = []
    p.split("/").each do |part|
      next if part.empty?
      if part == "." || part == ".."
        out << part
      else
        key = part.downcase
        ents = ci_entries(dir) or return nil
        real = ents[key] || (ci_entries(dir, true) || {})[key]
        return nil unless real
        out << real
      end
      dir = dir == "/" ? "/#{out.last}" : "#{dir}/#{out.last}"
    end
    return nil if out.empty?
    (abs ? "/" : "") + out.join("/")
  rescue StandardError
    nil
  end

  def self.read_mode?(args)
    m = args[0]
    m.nil? || (m.is_a?(String) && m.start_with?("r") && !m.include?("+"))
  end
end

if Kernel.private_method_defined?(:load_data) || Kernel.method_defined?(:load_data)
  module Kernel
    alias portal_ci_load_data load_data
    def load_data(file, *rest)
      portal_ci_load_data(file, *rest)
    rescue Errno::ENOENT
      alt = PortalCompat.ci_path(file)
      raise if !alt || alt == file
      portal_ci_load_data(alt, *rest)
    end
    private :load_data
    module_function :load_data
  end
end

[File, FileTest].each do |mod|
  mod.singleton_class.class_eval do
    [:exist?, :file?, :directory?].each do |m|
      next unless method_defined?(m)
      orig = :"portal_ci_#{m.to_s.chomp('?')}?"
      alias_method orig, m
      define_method(m) do |f|
        next true if send(orig, f)
        alt = f.is_a?(String) ? PortalCompat.ci_path(f) : nil
        !alt.nil? && alt != f && send(orig, alt)
      end
    end
  end
end

class << File
  alias portal_ci_open open
  def open(name, *args, **kw, &blk)
    if name.is_a?(String) && PortalCompat.read_mode?(args) && !File.portal_ci_exist?(name)
      alt = PortalCompat.ci_path(name)
      name = alt if alt
    end
    portal_ci_open(name, *args, **kw, &blk)
  end
end

module PortalCompat
  # Pokemon Essentials' map view 1 ("custom", Uranium's default) draws the
  # map in Ruby with CustomTilemap: slow on the handheld's CPU (Uranium ran
  # at 25-28 FPS outdoors) and it left black lines below houses. Map view 0
  # uses mkxp-z's Tilemap, drawn on the GPU, through Essentials'
  # SynchronizedTilemap.
  #
  # SynchronizedTilemapAutotilesInternal#sync only hands autotiles with more
  # than one frame to the Tilemap ("if frames>1 && ..."), so plain 96x128
  # autotiles such as paths never reached it and were drawn black. Map view
  # 0 is only picked once that is fixed. View 2 (perspective) stays.
  MAP_VIEW = /^(\s*MAPVIEWMODE\s*=\s*)1\b/n
  AUTOTILE_SYNC = /if\s+frames\s*>\s*1\s*&&\s*@atframe\[i\]\s*!=\s*frame\b/n

  def self.fix_map_view(scripts)
    synced = false
    scripts.each_with_index do |s, i|
      next unless s.is_a?(Array) && s[3].is_a?(String)
      t = s[3].b
      next unless t.include?("class SynchronizedTilemapAutotilesInternal")
      if t =~ AUTOTILE_SYNC
        s[3] = t.sub(AUTOTILE_SYNC, "if @atframe[i]!=frame && @atframes[i][frame] # PortalOS: static autotiles too").force_encoding(s[3].encoding)
        STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: SynchronizedTilemap passes static autotiles")
        synced = true
      end
    end
    if synced
      scripts.each_with_index do |s, i|
        next unless s.is_a?(Array) && s[3].is_a?(String)
        t = s[3].b
        next unless t =~ MAP_VIEW
        s[3] = t.sub(MAP_VIEW) { "#{$1}0 # PortalOS: mkxp-z Tilemap" }.force_encoding(s[3].encoding)
        STDOUT.puts("[rgss_compat] #{format('%03d:%s', i, s[1].to_s)}: map view 0 (mkxp-z Tilemap)")
      end
    end
    STDOUT.flush
  end
end

if defined?($RGSS_SCRIPTS) && $RGSS_SCRIPTS.is_a?(Array)
  PortalCompat.fix_map_view($RGSS_SCRIPTS)
  PortalCompat.fix_essentials_screen($RGSS_SCRIPTS)
  PortalCompat.fix_keyboard_entry($RGSS_SCRIPTS)
  PortalCompat.fix_byte_index($RGSS_SCRIPTS)
  PortalCompat.apply($RGSS_SCRIPTS)
  PortalCompat.fix_temp_paths($RGSS_SCRIPTS)
  PortalCompat.fix_fmodex($RGSS_SCRIPTS)
  PortalCompat.fix_stringinput($RGSS_SCRIPTS)
  PortalCompat.fix_proc_return($RGSS_SCRIPTS)
end
