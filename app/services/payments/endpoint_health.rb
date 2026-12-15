# frozen_string_literal: true

module Payments
  # DNS и срок TLS-сертификата. Проверка сертификата не отключается.
  module EndpointHealth
    module_function

    def dns(host)
      return "DNS" if host.blank?

      ips = Resolv.getaddresses(host.to_s)
      ips.any? ? nil : "DNS"
    rescue Resolv::ResolvError, SocketError
      "DNS"
    end

    def tls(host)
      return "TLS" if host.blank?

      tcp = TCPSocket.new(host, 443)
      context = OpenSSL::SSL::SSLContext.new
      context.verify_mode = TbankHttp::VERIFY_MODE
      context.cert_store = TbankHttp.cert_store
      ssl = OpenSSL::SSL::SSLSocket.new(tcp, context)
      ssl.hostname = host
      ssl.connect
      cert = ssl.peer_cert
      return "TLS" if cert.nil? || cert.not_after < 14.days.from_now

      nil
    rescue OpenSSL::SSL::SSLError, SocketError, SystemCallError, IOError
      "TLS"
    ensure
      ssl&.close
      tcp&.close
    end
  end
end
