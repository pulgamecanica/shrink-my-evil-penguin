class WorkerCheck < Check
  def title = "Worker"
  def group = "System"
  def call = pass("Running on #{Socket.gethostname} (pid #{Process.pid})")
end
