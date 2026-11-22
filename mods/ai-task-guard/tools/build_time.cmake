# Writes this build's time for src/main.cpp to log. CMakeLists.txt runs it on every build.
string(TIMESTAMP now "%Y-%m-%d %H:%M UTC" UTC)
file(WRITE "${OUT}" "#define ATG_BUILT \"${now}\"\n")
