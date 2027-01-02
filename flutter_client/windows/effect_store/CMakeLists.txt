# Popcorn's d3dcompiler_47.dll (see effect_store.cpp): beside the program in
# place of the one media_kit brings, which is Windows' own, an older copy.
add_library(effect_store SHARED "effect_store.cpp" "d3dcompiler_47.def")
apply_standard_settings(effect_store)
set_target_properties(effect_store PROPERTIES OUTPUT_NAME "d3dcompiler_47")
target_compile_definitions(effect_store PRIVATE "NOMINMAX")
target_link_libraries(effect_store PRIVATE
  "bcrypt.lib" "shell32.lib" "ole32.lib")
