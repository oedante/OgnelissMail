#
# Mac: прокси системы для почтовых серверов (2.6.5, метод proxyFor) и режим
# совместимости со шлюзом (2.7.20): запросы к Exchange через сетевой стек
# macOS (NSURLSession), как у Почты Apple — тот же код, что у iPhone.
#
Pod::Spec.new do |s|
  s.name             = 'ogneliss_native_http'
  s.version          = '1.0.0'
  s.summary          = 'HTTP через сетевой стек системы для Ogneliss Mail на Mac.'
  s.description      = 'Канал ogneliss/native_http: запросы к почтовому серверу через NSURLSession, прокси и PAC для адреса сервера.'
  s.homepage         = 'https://ogneliss.ru'
  s.license          = { :type => 'Apache-2.0' }
  s.author           = { 'Ogneliss' => 'support@ogneliss.ru' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  # 12.0 — минимум Flutter 3.47 и приложения (scripts/build_macos.sh);
  # SecTrustCopyCertificateChain — с macOS 12.
  s.platform         = :osx, '12.0'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
