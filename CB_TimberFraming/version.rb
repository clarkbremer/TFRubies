module CB_TF
  base_name = File.dirname(__FILE__).split("/").last
  const_set("#{base_name}_VERSION", "3.1.13")
  const_set("#{base_name}_DATE", "8/3/2026")
end
