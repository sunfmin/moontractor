// tide-cli skeleton 42, 293bd31dc57c0c54: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// Windows' search is given its inputs, so any system holds it, and no
/// other test of the process sees an environment it changed.
async test "rm is /bin/rm but on Windows, where it is the first rm.exe the search path holds" {
  with_dir("scratch-rm", async fn(dir) {
    for name in ["without", "first", "second"] {
      @fs.mkdir("\{dir}/\{name}")
    }
    @fs.write_text("\{dir}/first/rm.exe", "")
    @fs.write_text("\{dir}/second/rm.exe", "")
    let holding = "\{dir}/without;\{dir}/first;\{dir}/second"
    assert_eq(rm_command(None, holding), "/bin/rm")
    assert_eq(rm_command(Some("Linux"), holding), "/bin/rm")
    let windows = Some("Windows_NT")
    assert_eq(rm_command(windows, holding), "\{dir}/first/rm.exe")
    assert_eq(rm_command(windows, ";\{holding}"), "\{dir}/first/rm.exe")
    assert_eq(rm_command(windows, ";\{dir}/without"), "rm")
  })
}
