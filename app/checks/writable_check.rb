class WritableCheck < Check
  def title = "Tmp dir writable"
  def needs_storage? = true

  def call
    tmp = Config.get(:tmp_dir)
    script = 'mkdir -p "$1" && echo ok > "$1/.smep-write-test" && rm -f "$1/.smep-write-test"'
    ok, out = Probe.run("sh", "-c", script, "sh", tmp)
    return pass("Can write to #{tmp}") if ok

    failure("Can't write to #{tmp}: #{out}",
            fix: "On the media server: mkdir -p <tmp dir> && chown 1000:1000 <tmp dir>; the export must be rw.")
  end
end
