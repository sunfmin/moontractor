// tide-cli skeleton 42, 71d7bea982253b5b: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
// stdout written as the bytes the tool prints. Windows' C runtime opens
// stdout in text mode, which writes each "\n" as "\r\n"; binary mode writes
// "\n", as every other host does.
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
void tide_cli_stdout_bytes(void) { _setmode(1, _O_BINARY); }
#else
void tide_cli_stdout_bytes(void) {}
#endif
