require "spinel-telemetry"

# A transport prints what it would POST; a real one calls an HTTP client
# and answers the response's status.
class PrintingTransport < SpinelTelemetry::Transport
  def post_envelope(url, body, content_type, headers)
    puts "POST #{url}"
    puts "Content-Type: #{content_type}"
    headers.each { |name, value| puts "#{name}: #{value}" }
    puts body.split("\n")[1]
    202
  end
end

client = SpinelTelemetry::Client.new("https://public@errors.example.com/42", PrintingTransport.new, "send/0.1.0")
begin
  raise ArgumentError, "quantity must be positive"
rescue ArgumentError => e
  context = { "order_id" => "7" }
  event = SpinelTelemetry::ErrorEvent.new(
    e.class.name, e.message, "orders#create", "req-1", "POST", "/orders",
    "production", "v1.4.0", true, context, Array.new(0) { "" }, Time.utc(2026, 12, 5, 9, 30)
  )
  status = client.send_error(event, Time.utc(2026, 12, 5, 9, 30, 1))
  puts "answered #{status}"
end
