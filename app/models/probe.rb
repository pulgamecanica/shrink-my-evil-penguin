module Probe
  Timeout = Class.new(StandardError)

  module_function

  def run(*cmd, timeout: 5, stderr: true)
    reader, writer = IO.pipe
    pid = Process.spawn(*cmd, out: writer, err: stderr ? writer : File::NULL, pgroup: true)
    writer.close
    output = Thread.new { reader.read }
    output.report_on_exception = false
    waiter = Process.detach(pid)
    unless waiter.join(timeout)
      Process.kill("KILL", -pid) rescue nil
      raise Timeout, "`#{cmd.first}` did not answer within #{timeout}s (storage hung?)"
    end
    [ waiter.value.success?, output.value.to_s.strip ]
  rescue Errno::ENOENT
    [ false, "#{cmd.first}: command not found" ]
  ensure
    reader&.close
  end
end
