# frozen_string_literal: true

require "timeout"

module Payments
  # DNS и срок TLS-сертификата. Проверка сертификата не отключается.
  module EndpointHealth
    CONNECT_TIMEOUT = 3
    CHECK_TIMEOUT = 5
    # Не меньше суммы двух CHECK: иначе outer Timeout глотается rescue dns/tls.
    OVERALL_TIMEOUT = 12

    module_function

    def dns(host, timeout: CHECK_TIMEOUT)
      return "DNS" if host.blank?

      Timeout.timeout(timeout) do
        ips = Resolv.getaddresses(host.to_s)
        ips.any? ? nil : "DNS"
      end
    rescue Timeout::Error, Resolv::ResolvError, SocketError
      "DNS"
    end

    def tls(host, timeout: CHECK_TIMEOUT)
      return "TLS" if host.blank?

      tcp = nil
      ssl = nil
      connect_timeout = [ CONNECT_TIMEOUT, timeout ].min
      Timeout.timeout(timeout) do
        tcp = Socket.tcp(host, 443, connect_timeout: connect_timeout)
        context = OpenSSL::SSL::SSLContext.new
        context.verify_mode = TbankHttp::VERIFY_MODE
        context.cert_store = TbankHttp.cert_store
        ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
        ssl.hostname = host
        ssl.connect
        cert = ssl.peer_cert
        return "TLS" if cert.nil? || cert.not_after < 14.days.from_now

        nil
      end
    rescue Timeout::Error, OpenSSL::SSL::SSLError, SocketError, SystemCallError, IOError
      "TLS"
    ensure
      ssl&.close
      tcp&.close
    end

    # DNS + TLS одного хоста. Бюджет overall режет второй шаг, не затирает DNS.
    def problems(host)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      found = []
      found << "DNS" if dns(host) == "DNS"

      left = OVERALL_TIMEOUT - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      if left <= 0
        found << "TLS"
        return found.uniq
      end

      tls_timeout = [ CHECK_TIMEOUT, left ].min
      found << "TLS" if tls(host, timeout: tls_timeout) == "TLS"
      found
    end
  end
end
