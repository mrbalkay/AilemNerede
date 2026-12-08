Pod::Spec.new do |s|
  s.name             = 'hareket_algilama'
  s.version          = '0.1.0'
  s.summary          = 'Ailem Nerede? hareket algılama (Core Motion).'
  s.description      = 'Telefonun hareket algılaması: araçta, yürüyor, koşuyor, bisiklette, duruyor.'
  s.homepage         = 'https://ailemnerede.com.tr'
  s.license          = { :type => 'Proprietary' }
  s.author           = { 'Ailem Nerede?' => 'destek@ailemnerede.com.tr' }
  s.source           = { :path => '.' }
  s.source_files     = 'hareket_algilama/Sources/**/*.swift'
  s.dependency 'Flutter'
  s.frameworks       = 'CoreMotion'
  s.platform         = :ios, '13.0'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
