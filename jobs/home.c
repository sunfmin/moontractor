// Which file a path names, for a runner to see its store's file gone or
// replaced (home.mbt). Answers 0 and fills `id` with its device and inode, 1
// when no file is there, 2 when the host does not say.
#include <stdint.h>
#ifdef _WIN32
// SQLite holds its file open without FILE_SHARE_DELETE: none is removed or
// replaced under a runner.
int32_t moontractor_file_id(const uint8_t *path, int64_t *id) {
  (void)path;
  (void)id;
  return 2;
}
#else
#include <errno.h>
#include <sys/stat.h>
int32_t moontractor_file_id(const uint8_t *path, int64_t *id) {
  struct stat at;
  if (stat((const char *)path, &at) != 0) {
    return errno == ENOENT || errno == ENOTDIR ? 1 : 2;
  }
  id[0] = (int64_t)at.st_dev;
  id[1] = (int64_t)at.st_ino;
  return 0;
}
#endif
