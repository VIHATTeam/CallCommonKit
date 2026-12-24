# Vendored version: 1.0.8
# Binary form: the Swift bridge ships compiled (call_common_kit.xcframework) next to the native CallCommonKit.xcframework.
Pod::Spec.new do |s|
  s.name             = 'call_common_kit'
  s.version          = '1.0.5'
  s.summary          = 'Flutter bridge for the CallCommonKit calling SDK.'
  s.description      = <<-DESC
Thin Flutter bridge over the CallCommonKit native SDK: commands from Dart, events back to Dart.
                       DESC
  s.homepage         = 'https://github.com/VIHATTeam/CallCommonKit'
  s.license          = { :type => 'Proprietary', :text => 'Copyright (c) 2026 OMI JSC, a member of VIHAT Group. All rights reserved. See LICENSE.' }
  s.author           = { 'VIHAT' => 'support@vihat.vn' }
  s.source           = { :path => '.' }
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.swift_version = '5.0'

  # Both frameworks are dynamic xcframeworks. The names must equal their module names: CocoaPods links -framework <name>.
  s.vendored_frameworks = 'call_common_kit/call_common_kit.xcframework', 'Frameworks/CallCommonKit.xcframework'
  s.preserve_paths = 'call_common_kit/call_common_kit.xcframework', 'Frameworks/CallCommonKit.xcframework'

  # The xcframework simulator slices are arm64 only; Flutter.framework has no i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64' }
  s.user_target_xcconfig = { 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64' }
end
