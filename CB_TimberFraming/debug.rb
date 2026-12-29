# Debug information for developers.
#
# The Ruby Console stays quiet for normal use (Extension Warehouse requirement).
# To see the debug information, type this in the Ruby Console:
#   CB_TF.debug_mode = true
# SketchUp remembers it until you set it back to false.
module CB_TF

  def CB_TF.debug_mode?
    @debug_mode = Sketchup.read_default("TF", "debug", 0).to_i == 1 if @debug_mode.nil?
    @debug_mode
  end

  def CB_TF.debug_mode=(on)
    Sketchup.write_default("TF", "debug", on ? 1 : 0)
    @debug_mode = on ? true : false
  end

  # Use this instead of puts / print.
  def CB_TF.debug(message)
    puts "TF Extensions: #{message}" if debug_mode?
    nil
  end

end # module CB_TF
