echo off
"c:\Program Files\7-Zip\7z.exe" a -r -tzip CB_TimberFraming CB_TimberFraming CB_TimberFraming.rb
move /y CB_TimberFraming.zip CB_TimberFraming.rbz
for /f "tokens=* delims=" %%A in ('ruby report_version.rb') do (
    set "ver=%%A"
)
move /y CB_TimberFraming.rbz CB_TimberFraming_%ver%.rbz
copy /y CB_TimberFraming_%ver%.rbz ..\Public
echo Created RBZ file CB_TimberFraming_%ver%.rbz