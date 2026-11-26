# Runs a command in a child process with a timeout. Anything touching /data goes through here:
# on a `hard` NFS mount a dead server blocks the caller forever, and a stuck child can't take the worker with it.
module Probe
  Timeout = Class.new(StandardError)

  module_function

  # Returns [success, output]. Raises Probe::Timeout. stderr: false keeps warnings out of parsed output (JSON).
  def run(*cmd, timeout: 5, stderr: true)
    reader, writer = IO.pipe
    pid = Process.spawn(*cmd, out: writer, err: stderr ? writer : File::NULL, pgroup: true)
    writer.close
    output = Thread.new { reader.read } # read while it runs, so big outputs can't fill the pipe and stall it
    output.report_on_exception = false   # on timeout the pipe is closed under it; that is expected
    waiter = Process.detach(pid)
    unless waiter.join(timeout)
      Process.kill("KILL", -pid) rescue nil # a process stuck on NFS may not even die; we just stop waiting
      raise Timeout, "`#{cmd.first}` did not answer within #{timeout}s (storage hung?)"
    end
    [ waiter.value.success?, output.value.to_s.strip ]
  rescue Errno::ENOENT
    [ false, "#{cmd.first}: command not found" ]
  ensure
    reader&.close
  end
end
