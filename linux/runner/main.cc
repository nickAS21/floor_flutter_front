#include <cstdlib>
#include "my_application.h"

int main(int argc, char** argv) {
  setenv("GDK_BACKEND", "x11", 1);
  setenv("__EGL_VENDOR_LIBRARY_FILENAMES", "/usr/share/glvnd/egl_vendor.d/50_mesa.json", 1);

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}