# Its row doubles as the worker heartbeat: the web UI reports the worker down when this row goes stale.
class WorkerCheck < Check
  def title = "Worker"
  def group = "System"
  def call = pass("Running on #{Socket.gethostname} (pid #{Process.pid})")
end
