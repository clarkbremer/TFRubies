# Register and Load TF Extensions
require 'sketchup.rb'
require 'extensions.rb'
base_name = "CB_TimberFraming"
Sketchup.require "CB_TimberFraming/version" # also finds encrypted (.rbe) files
tf_extensions = SketchupExtension.new "TF Extensions", "CB_TimberFraming/tf"
tf_extensions.version = CB_TF.const_get("#{base_name}_VERSION")
tf_extensions.description = "Extensions for Timber Framers."
tf_extensions.copyright = "Copyright (c) 2023, Clark Bremer"
tf_extensions.creator = "Clark Bremer"
Sketchup.register_extension tf_extensions, true
