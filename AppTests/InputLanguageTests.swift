import Testing

@Suite struct InputLanguageTests {
    @Test func onlyComposingLanguages() {
        for language in ["zh-Hans", "zh-Hant-TW", "yue-Hant", "ja-JP", "ko-KR", "ko_KR"] { #expect(InputMethod.composes(language: language)) }
        for language in ["es-ES", "en-US", "emoji", "dictation", ""] { #expect(!InputMethod.composes(language: language)) }
    }
}
