# App Store Connect API ile geliştirme sertifikaları (yalnızca Ruby standart kitaplığı).
# Bulut imzalı her CI çalıştırması Xcode'un "Created via API" adlı yeni bir geliştirme
# sertifikası üretmesine yol açar; anahtarı çalıştırıcıyla kaybolur ve Apple'ın sınırı dolar.
# ios-bulut.sh arşivden önce listeyi alır, sonra yalnızca bu çalıştırmanın ürettiklerini iptal eder.
#
#   ruby asc-sertifika.rb liste            -> her satırda "kimlik<TAB>ad<TAB>görünen ad"
#   ruby asc-sertifika.rb iptal KİMLİK...  -> verilen sertifikaları iptal eder
#
# Ortam: ASC_KEY_PATH (.p8), APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID
# ASC_API_BASE yalnızca deneme içindir (varsayılan: https://api.appstoreconnect.apple.com).
require 'openssl'
require 'json'
require 'net/http'
require 'uri'

API = ENV.fetch('ASC_API_BASE', 'https://api.appstoreconnect.apple.com')

def b64url(s)
  [s].pack('m0').tr('+/', '-_').delete('=')
end

# ES256 JWT: imza DER'den 32+32 baytlık r||s biçimine çevrilir
def jeton
  key = OpenSSL::PKey::EC.new(File.read(ENV.fetch('ASC_KEY_PATH')))
  now = Time.now.to_i
  header = { alg: 'ES256', kid: ENV.fetch('APP_STORE_CONNECT_KEY_ID'), typ: 'JWT' }
  payload = { iss: ENV.fetch('APP_STORE_CONNECT_ISSUER_ID'), iat: now, exp: now + 600, aud: 'appstoreconnect-v1' }
  girdi = b64url(header.to_json) + '.' + b64url(payload.to_json)
  der = key.sign(OpenSSL::Digest.new('SHA256'), girdi)
  r, s = OpenSSL::ASN1.decode(der).value.map { |v| v.value.to_s(2).rjust(32, "\x00".b)[-32, 32] }
  girdi + '.' + b64url(r + s)
end

def istek(yontem, yol)
  uri = URI(yol.start_with?('http') ? yol : API + yol)
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = uri.scheme == 'https'
  http.open_timeout = 20
  http.read_timeout = 60
  req = (yontem == :delete ? Net::HTTP::Delete : Net::HTTP::Get).new(uri)
  req['Authorization'] = "Bearer #{jeton}"
  res = http.request(req)
  raise "#{yontem.upcase} #{uri.path}: HTTP #{res.code} #{res.body}" unless res.code.start_with?('2')
  res.body.to_s.empty? ? {} : JSON.parse(res.body)
end

case ARGV.shift
when 'liste'
  yol = '/v1/certificates?filter[certificateType]=DEVELOPMENT,IOS_DEVELOPMENT&limit=200&fields[certificates]=name,displayName,certificateType'
  while yol
    cevap = istek(:get, yol)
    cevap.fetch('data', []).each do |c|
      a = c['attributes'] || {}
      puts [c['id'], a['name'], a['displayName']].map { |v| v.to_s.tr("\t\n", '  ') }.join("\t")
    end
    yol = cevap.dig('links', 'next')
  end
when 'iptal'
  ARGV.each do |id|
    raise "geçersiz kimlik: #{id}" unless id.match?(/\A[A-Za-z0-9]+\z/)
    istek(:delete, "/v1/certificates/#{id}")
    puts "iptal edildi: #{id}"
  end
else
  abort 'Kullanım: asc-sertifika.rb liste | iptal KİMLİK...'
end
