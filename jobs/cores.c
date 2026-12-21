// The host's online cores, read in this process: what `getconf
// _NPROCESSORS_ONLN` answers, without starting it. 0 when the host answers
// none.
#include <stdint.h>
#ifdef _WIN32
#include <windows.h>
int32_t tide_cli_online_cores(void) {
  DWORD n = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
  return n > INT32_MAX ? INT32_MAX : (int32_t)n;
}
#else
#include <unistd.h>
int32_t tide_cli_online_cores(void) {
  long n = sysconf(_SC_NPROCESSORS_ONLN);
  if (n < 1) {
    return 0;
  }
  return n > INT32_MAX ? INT32_MAX : (int32_t)n;
}
#endif
