/* Briefcase installs only packages with a UE4SS C++ mod. UE4SS loads this, finds no start_mod,
   logs a warning and unloads it; the mod itself is Scripts/main.lua. */
#include <windows.h>

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID reserved) { return TRUE; }
