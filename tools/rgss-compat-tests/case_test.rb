# Case-insensitive file lookups (Uranium: "Graphics/windowskins/frlgtextskin"
# while the folder is "Windowskins"). Runs without the game: builds a small
# folder tree, stubs mkxp-z's load_data, then loads rgss_compat.rb.
require "tmpdir"
module Kernel
  def load_data(f) # mkxp-z: case-sensitive like the file system
    raise Errno::ENOENT, f unless File.portal_test_exist?(f)
    File.binread(f)
  end
  module_function :load_data
end
class << File; alias portal_test_exist? exist?; end
dir = Dir.mktmpdir
Dir.chdir(dir)
Dir.mkdir("Graphics"); Dir.mkdir("Graphics/Windowskins")
File.binwrite("Graphics/Windowskins/frlgtextskin.png", "PNG")
load "/u/tools/rgss_compat.rb"
ok = true
check = lambda { |name, cond| puts "#{name.ljust(58)} #{cond ? 'OK' : 'FAIL'}"; ok &&= cond }
check.("load_data exact case", load_data("Graphics/Windowskins/frlgtextskin.png") == "PNG")
check.("load_data lower-case folder", (load_data("Graphics/windowskins/frlgtextskin.png") rescue nil) == "PNG")
check.("FileTest.exist? lower-case folder", FileTest.exist?("Graphics/windowskins/frlgtextskin.png"))
check.("File.exist? mixed case", File.exist?("graphics/WINDOWSKINS/FrlgTextSkin.png"))
check.("File.directory? lower-case", File.directory?("graphics/windowskins"))
check.("File.open read, lower-case", (File.open("Graphics/windowskins/frlgtextskin.png", "rb") { |f| f.read } rescue nil) == "PNG")
check.("missing file stays missing", !File.exist?("Graphics/windowskins/nothere.png") && ((load_data("Graphics/nothere") rescue :enoent) == :enoent))
check.("file added later is found (folder read again)", !File.exist?("Graphics/windowskins/later.png") &&
  (sleep(0.01); File.binwrite("Graphics/Windowskins/Later.png", "L"); File.exist?("graphics/windowskins/later.png")))
reads = 0
Dir.singleton_class.class_eval { alias_method :t_children, :children; define_method(:children) { |d, *a| reads += 1; t_children(d, *a) } }
20.times { File.exist?("Graphics/windowskins/missing#{rand(9)}.png") }
check.("misses do not read the folder again", reads == 0)
File.open("Graphics/windowskins/new.txt", "wb") { |f| f.write("x") } rescue nil
check.("write mode is not redirected", !File.portal_test_exist?("Graphics/Windowskins/new.txt"))
puts(ok ? "case: all OK" : "case: FAIL")
