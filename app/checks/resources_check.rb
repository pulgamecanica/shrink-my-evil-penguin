class ResourcesCheck < Check
  def title = "Container limits"
  def group = "System"

  def call
    cpu = File.read("/sys/fs/cgroup/cpu.max").split
    mem = File.read("/sys/fs/cgroup/memory.max").strip
    cpus = cpu.first == "max" ? nil : (cpu[0].to_f / cpu[1].to_f).round(1)
    memory = mem == "max" ? nil : "#{(mem.to_i / 1024.0**3).round(1)} GiB"
    return pass("#{cpus} CPUs, #{memory} memory") if cpus && memory

    warning("No #{[ ('CPU' unless cpus), ('memory' unless memory) ].compact.join(' or ')} limit: an encode can starve this host.",
            fix: "Set cpus: and mem_limit: on the worker service in compose.yaml.")
  rescue Errno::ENOENT
    skip("Not running in a container (no cgroup v2 limits to read)")
  end
end
