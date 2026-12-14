# video_player_win and webview_flutter_windows each download their own nuget.exe
# to the same path and reject the other one's version. Give both a single copy,
# checked against the hash published in webview_flutter_windows 1.3.2. Both use
# find_program(NUGET), which keeps a value that is already set.
set(penna_nuget "${CMAKE_CURRENT_LIST_DIR}/../dist/cache/nuget-7.6.0.exe")
file(DOWNLOAD https://dist.nuget.org/win-x86-commandline/v7.6.0/nuget.exe "${penna_nuget}"
  EXPECTED_HASH SHA256=751ee5e79481626a428c1241dc7f94bca2739b32588e669715bc5fb54d8fb8a2
  TLS_VERIFY ON)
get_filename_component(penna_nuget "${penna_nuget}" ABSOLUTE)
set(NUGET "${penna_nuget}" CACHE FILEPATH "nuget.exe shared by plugins" FORCE)
