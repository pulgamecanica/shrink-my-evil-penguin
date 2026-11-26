class HardlinksCheck < Check
  def title = "Hardlinks visible"
  def needs_storage? = true

  def call
    existing = libraries.select { Probe.run("test", "-d", _1).first }
    return warning("No library folders found", fix: "Check the paths in Settings → System.") if existing.empty?

    _, out = Probe.run("find", *existing, "-type", "f", "-links", "+1", "-print", "-quit", timeout: 30)
    return pass("Seeding files detected, e.g. #{File.basename(out)}") if out.present?

    warning("No hardlinked files found. Fine if nothing is seeding; otherwise the *arrs may be copying instead of hardlinking.")
  end
end
