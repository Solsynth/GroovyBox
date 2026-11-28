Pod::Spec.new do |s|
  s.name             = 'web_cookie_auth'
  s.version          = '0.1.0'
  s.summary          = 'Native WebView cookie sign-in helper for GroovyBox.'
  s.description      = <<-DESC
Presents a WKWebView sign-in sheet/window and returns the Cookie header string.
                       DESC
  s.homepage         = 'https://github.com/LittleSheep/GroovyBox'
  s.license          = { :type => 'MIT' }
  s.author           = { 'GroovyBox' => 'dev@solsynth.dev' }

  s.source           = { :path => '.' }
  s.source_files = 'web_cookie_auth/Sources/web_cookie_auth/**/*'

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
