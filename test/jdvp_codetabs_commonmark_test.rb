# frozen_string_literal: true

require "minitest/autorun"
require "jdvp-codetabs-commonmark"

class JdvpCodeTabsCommonMarkTest < Minitest::Test
  def converter(config = { "commonmark" => { "extensions" => ["table"] } })
    Jekyll::Converters::Markdown::JdvpCodeTabsCommonMark.new(config)
  end

  def ghpages_converter(config = { "commonmark" => { "extensions" => ["table"] } })
    Jekyll::Converters::Markdown::CommonMarkGhPages.new(config)
  end

  def test_single_code_block_without_tabs
    md = <<~MD
      ```kotlin
      val x = 1
      ```
    MD

    html = converter.convert(md)

    assert_includes html, '<div class="code_switcher_container_parent '
    assert_includes html, '<button class="code_switcher_theme_button" onclick="updateTheme(true)"></button>'
    assert_includes html, '<div class="language-kotlin highlighter-rouge">'
    assert_includes html, '<div class="highlight">'
    refute_includes html, "code-tab-container"
    refute_includes html, "code_switcher_copy_button"
    refute_includes html, "code_copied_snackbar"
  end

  def test_single_code_block_with_custom_label_uses_tabs
    md = <<~MD
      ```md Markdown Example
      Hello world
      ```
    MD

    html = converter.convert(md)

    assert_includes html, '<ul class="code-tab-container '
    assert_includes html, '<ul class="code-tab-switcher '
    assert_includes html, ">Markdown Example</a>"
    assert_includes html, '<li class="code_switcher_container_parent active-tab code_switcher_md '
    refute_includes html, "code_switcher_copy_button"
  end

  def test_copy_enabled_and_line_ranges_with_single_snackbar
    md = <<~MD
      ```md codeCopyEnabled
      line 0
      ```

      Some prose between blocks.

      ```md Disjoint + Range codeCopyEnabled="2, 4, 6-8"
      line 0
      line 1
      line 2
      ```
    MD

    html = converter.convert(md)

    assert_equal 1, html.scan('id="code_copied_snackbar"').size
    assert_match(/onclick="copyText\('[0-9a-f-]+', ''\)"/, html)
    assert_match(/onclick="copyText\('[0-9a-f-]+', '2, 4, 6-8'\)"/, html)
    assert_includes html, ">Disjoint + Range</a>"
  end

  def test_multiple_consecutive_code_blocks_group_into_tabs
    md = <<~MD
      ```kotlin Kotlin
      data class Example(val text: String)
      ```

      ```java codeCopyEnabled
      class Example {}
      ```
    MD

    html = converter.convert(md)

    assert_equal 1, html.scan("code-tab-container").size
    assert_equal 1, html.scan("code-tab-switcher").size
    assert_includes html, '<li class="active-tab code_switcher_kotlin">'
    assert_includes html, ">Kotlin</a>"
    assert_includes html, '<li class=" code_switcher_java">'
    assert_includes html, ">java</a>"
    assert_equal 1, html.scan("code_switcher_copy_button").size
    assert_equal 1, html.scan('<li class="code_switcher_container_parent active-tab ').size
    assert_equal 2, html.scan('<li class="code_switcher_container_parent').size
  end

  def test_plain_code_block_without_language_escapes_html
    md = <<~MD
      ```
      <div>hello & world</div>
      ```
    MD

    html = converter.convert(md)

    assert_includes html, "<pre><code>&lt;div&gt;hello &amp; world&lt;/div&gt;\n</code></pre>"
  end

  def test_heading_ids_and_deduplication
    md = <<~MD
      ### Single code block

      ### Single code block

      ### Advanced code copying (Added in [v1.1.0](https://example.com))
    MD

    html = converter.convert(md)

    assert_includes html, '<h3 id="single-code-block">Single code block</h3>'
    assert_includes html, '<h3 id="single-code-block-1">Single code block</h3>'
    assert_includes html, '<h3 id="advanced-code-copying-added-in-v110">Advanced code copying (Added in <a href="https://example.com">v1.1.0</a>)</h3>'
  end

  def test_gfm_tables_and_raw_html_passthrough
    md = <<~MD
      | A | B |
      |---|---|
      | 1 | 2 |

      <img src="/assets/photo.webp" style="max-width: 100%;"/>
    MD

    html = converter.convert(md)

    assert_includes html, "<table>"
    assert_includes html, '<img src="/assets/photo.webp" style="max-width: 100%;"/>'
  end

  def test_commonmark_ghpages_without_code_tabs
    md = <<~MD
      # Release Notes

      ```kotlin
      val x = 1
      ```
    MD

    html = ghpages_converter.convert(md)

    assert_includes html, '<h1 id="release-notes">Release Notes</h1>'
    assert_includes html, '<div class="language-kotlin highlighter-rouge">'
    refute_includes html, "code_switcher_container_parent"
  end

  def test_highlight_newline_placeholder_restored
    md = "<figure class=\"highlight\"><pre>line1#{JdvpCodeTabs::HIGHLIGHT_NEWLINE_PLACEHOLDER}line2</pre></figure>"

    html = converter.convert(md)

    assert_includes html, "line1\nline2"
    refute_includes html, JdvpCodeTabs::HIGHLIGHT_NEWLINE_PLACEHOLDER
  end

  def test_escapes_tab_labels_and_sanitizes_language_class
    md = <<~MD
      ```c++ C++ <template> & friends
      int main() {}
      ```
    MD

    html = converter.convert(md)

    assert_includes html, ">C++ &lt;template&gt; &amp; friends</a>"
    assert_includes html, "code_switcher_c--"
    refute_includes html, "code_switcher_c++"
  end

  def test_enforces_unsafe_render_option_for_transformed_blocks
    cfg = {
      "commonmark" => {
        "render" => { "unsafe" => false, "escape" => true }
      }
    }
    md = <<~MD
      # Title

      ```ruby
      puts 1
      ```
    MD

    html = converter(cfg).convert(md)

    assert_includes html, '<h1 id="title">Title</h1>'
    assert_includes html, "code_switcher_container_parent"
    refute_includes html, "raw HTML omitted"
  end
end
