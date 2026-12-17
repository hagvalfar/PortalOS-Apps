# portal.rb: PortalOS preload script for mkxp-z.
#
# RPG Maker games report errors with print/p/msgbox, which mkxp-z shows in a
# message box. A handheld without a window manager never shows that box: the
# game just seems to quit. Every message is written to the log as well, so
# launch.sh can explain it (for example a missing RTP file).

module Kernel
  [:print, :p, :msgbox, :msgbox_p].each do |name|
    next unless private_method_defined?(name) || method_defined?(name)
    orig = :"portal_orig_#{name}"
    alias_method orig, name
    inspect_args = name == :p || name == :msgbox_p
    define_method(name) do |*args|
      begin
        text = args.map { |a| inspect_args ? a.inspect : a.to_s }.join(inspect_args ? "\n" : "")
        STDOUT.puts("[game message] #{text}")
        STDOUT.flush
      rescue StandardError
      end
      send(orig, *args)
    end
    private name
    module_function name
  end
end
