# Register and Load TF Extensions
require 'sketchup.rb'
require 'extensions.rb'

# Files are found next to this one, so the plugin also works from a folder
# outside Plugins (handy for development).
unless file_loaded?(__FILE__)
  base_name = "CB_TimberFraming"
  tf_path = File.join(File.dirname(__FILE__), base_name)
  Sketchup.require File.join(tf_path, "version") # without .rb: also finds encrypted (.rbe) files
  tf_extensions = SketchupExtension.new "TF Extensions", File.join(tf_path, "tf")
  tf_extensions.version = CB_TF.const_get("#{base_name}_VERSION")
  tf_extensions.description = "Extensions for Timber Framers."
  tf_extensions.copyright = "Copyright (c) 2023, Clark Bremer"
  tf_extensions.creator = "Clark Bremer"
  Sketchup.register_extension tf_extensions, true
  file_loaded(__FILE__)
end
