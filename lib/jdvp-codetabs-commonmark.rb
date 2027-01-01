# frozen_string_literal: true

require "cgi"
require "commonmarker"
require "fileutils"
require "jekyll"
require "rouge"
require "securerandom"

# Heading ID generation, Rouge code block formatting, and Liquid HighlightBlock
# integration are adapted from github/jekyll-commonmark-ghpages (MIT License).
module JdvpCodeTabs
  HIGHLIGHT_NEWLINE_PLACEHOLDER = "<br data-jekyll-commonmark-ghpages>"

  module OptionsBuilder
    module_function

    def build(config)
      cm_config = config.is_a?(Hash) ? (config["commonmark"] || {}) : {}

      parse_opts = {}
      render_opts = { unsafe: true }
      extension_opts = {}

      valid_parse = Commonmarker::Config::OPTIONS[:parse].keys
      valid_render = Commonmarker::Config::OPTIONS[:render].keys
      valid_extension = Commonmarker::Config::OPTIONS[:extension].keys

      # Support native commonmarker 3.x nested hash options if provided
      merge_hash_options(cm_config["parse"], parse_opts, valid_parse, "parse option")
      merge_hash_options(cm_config["render"], render_opts, valid_render, "render option")
      merge_hash_options(cm_config["extension"], extension_opts, valid_extension, "extension")

      # Support legacy jekyll-commonmark array format:
      #   commonmark:
      #     options: ["SMART", "UNSAFE", "HARDBREAKS", "FOOTNOTES", ...]
      #     extensions: ["table", "strikethrough", ...]
      Array(cm_config["options"]).each do |opt|
        sym = opt.to_s.downcase.to_sym
        next if sym == :default

        if valid_parse.include?(sym)
          parse_opts[sym] = true
        elsif valid_render.include?(sym)
          render_opts[sym] = true
        elsif valid_extension.include?(sym)
          extension_opts[sym] = true
        else
          Jekyll.logger.warn "CommonMark:", "#{opt} is not a valid option"
        end
      end

      Array(cm_config["extensions"]).each do |ext|
        sym = ext.to_s.downcase.to_sym
        if valid_extension.include?(sym)
          extension_opts[sym] = true
        else
          Jekyll.logger.warn "CommonMark:", "#{ext} is not a valid extension"
        end
      end

      if render_opts[:unsafe] == false
        Jekyll.logger.warn "CommonMark:", "render.unsafe=false is not supported because transformed headings and code blocks require raw HTML; forcing unsafe=true"
      end
      if render_opts[:escape] == true
        Jekyll.logger.warn "CommonMark:", "render.escape=true is not supported because transformed headings and code blocks require raw HTML; forcing escape=false"
      end
      render_opts[:unsafe] = true
      render_opts[:escape] = false

      {
        parse: parse_opts,
        render: render_opts,
        extension: extension_opts
      }
    end

    def merge_hash_options(raw_hash, target, valid_keys, label)
      return unless raw_hash.is_a?(Hash)

      raw_hash.each do |key, value|
        sym = key.to_s.downcase.to_sym
        if valid_keys.include?(sym)
          target[sym] = value
        else
          Jekyll.logger.warn "CommonMark:", "#{key} is not a valid #{label}"
        end
      end
    end
  end

  class BaseTransformer
    PLUGINS = { syntax_highlighter: nil }.freeze

    def initialize(cm_options)
      @cm_options = cm_options
      @cm_renderer = Commonmarker.new(options: @cm_options, plugins: PLUGINS)
      @used_ids = {}
    end

    def convert(content)
      doc = @cm_renderer.parse(content.to_s.encode(Encoding::UTF_8))
      transform_headings(doc)
      transform_code_blocks(doc)
      html = @cm_renderer.to_html(doc)
      html.gsub(HIGHLIGHT_NEWLINE_PLACEHOLDER, "\n")
    end

    protected

    def transform_headings(doc)
      headings = []
      doc.walk do |node|
        headings << node if node.type == :heading
      end

      headings.each do |node|
        level = node.header_level
        rendered = @cm_renderer.to_html(node)
        inner_html = rendered.sub(/\A<h#{level}[^>]*>/, "").sub(%r{</h#{level}>\s*\z}, "")
        id = generate_id(inner_html)
        replace_with_html_block(node, "<h#{level} id=\"#{id}\">#{inner_html}</h#{level}>\n")
      end
    end

    def transform_code_blocks(doc)
      code_blocks = []
      doc.walk do |node|
        code_blocks << node if node.type == :code_block
      end

      code_blocks.each do |node|
        replace_with_html_block(node, render_code_block_html(node))
      end
    end

    def render_code_block_html(node)
      fence = node.fence_info
      lang = fence && !fence.empty? ? fence.split(/[\s,]/)[0] : nil
      content = node.string_content

      if lang && (lexer = ::Rouge::Lexer.find_fancy(lang, content))
        highlighted = ::Rouge::Formatters::HTMLLegacy.new(css_class: "highlight").format(lexer.lex(content))
        "<div class=\"language-#{CGI.escapeHTML(lang)} highlighter-rouge\">#{highlighted}</div>\n"
      else
        render_plain_code_block(lang, content)
      end
    end

    def render_plain_code_block(lang, content)
      escaped_content = CGI.escapeHTML(content)
      if @cm_options.dig(:render, :github_pre_lang)
        lang_attr = lang ? " lang=\"#{CGI.escapeHTML(lang)}\"" : ""
        "<pre#{lang_attr}><code>#{escaped_content}</code></pre>\n"
      else
        class_attr = lang ? " class=\"language-#{CGI.escapeHTML(lang)}\"" : ""
        "<pre><code#{class_attr}>#{escaped_content}</code></pre>\n"
      end
    end

    def replace_with_html_block(node, html)
      html_node = Commonmarker::Node.new(:html_block)
      html_node.literal = html.end_with?("\n") ? html : "#{html}\n"
      node.replace(html_node)
    end

    private

    def generate_id(str)
      plain = str.gsub(/<[^>]+>/, "")
      gen_id = basic_generate_id(plain)
      gen_id = "section" if gen_id.empty?

      if @used_ids.key?(gen_id)
        @used_ids[gen_id] += 1
        "#{gen_id}-#{@used_ids[gen_id]}"
      else
        @used_ids[gen_id] = 0
        gen_id
      end
    end

    def basic_generate_id(str)
      gen_id = str.gsub(/^[^a-zA-Z]+/, "")
      gen_id.tr!("^a-zA-Z0-9 -", "")
      gen_id.tr!(" ", "-")
      gen_id.downcase!
      gen_id
    end
  end

  class CodeTabsTransformer < BaseTransformer
    def initialize(cm_options)
      super
      @added_copy_snackbar = false
    end

    protected

    def transform_code_blocks(doc)
      # Collect only the first node of each contiguous run of sibling code blocks
      groups = []
      doc.walk do |node|
        next unless node.type == :code_block
        next if node.previous_sibling&.type == :code_block

        group = [node]
        cursor = node.next_sibling
        while cursor&.type == :code_block
          group << cursor
          cursor = cursor.next_sibling
        end
        groups << group
      end

      groups.each do |group|
        html = render_code_block_group(group)
        first_node = group.first
        group[1..].each(&:delete)
        replace_with_html_block(first_node, html)
      end
    end

    private

    def render_code_block_group(group)
      buffer = +""

      if group.size == 1 && !using_custom_label?(group.first)
        node = group.first
        individual_code_block_id = SecureRandom.uuid
        append_snackbar_if_needed(buffer, node)

        buffer << "<div class=\"code_switcher_container_parent #{individual_code_block_id}\">"
        append_action_buttons(buffer, node, individual_code_block_id)
        buffer << render_code_block_html(node)
        buffer << "</div>\n"
      else
        append_snackbar_if_needed(buffer, group.find { |n| copy_action_enabled?(n) })
        append_tabbed_code_header(buffer, group)

        group.each_with_index do |node, index|
          individual_code_block_id = SecureRandom.uuid
          active_class = index.zero? ? " active-tab" : ""
          lang_class = code_language_switcher_class(node)

          buffer << "<li class=\"code_switcher_container_parent#{active_class} #{lang_class} #{individual_code_block_id}\">"
          append_action_buttons(buffer, node, individual_code_block_id)
          buffer << render_code_block_html(node)
          buffer << "</li>"
        end

        buffer << "</ul>\n"
      end

      buffer
    end

    def append_snackbar_if_needed(buffer, node)
      return unless node && copy_action_enabled?(node)
      return if @added_copy_snackbar

      buffer << "<div id=\"code_copied_snackbar\">Copied!</div>"
      @added_copy_snackbar = true
    end

    def append_action_buttons(buffer, node, block_id)
      buffer << "<div class=\"code_switcher_code_action_container\">"
      if copy_action_enabled?(node)
        buffer << "<button class=\"code_switcher_copy_button\" title=\"Copy\" onclick=\"copyText('#{block_id}', '#{code_copy_lines(node)}')\"></button>"
      end
      buffer << "<button class=\"code_switcher_theme_button\" onclick=\"updateTheme(true)\"></button>"
      buffer << "</div>"
    end

    def append_tabbed_code_header(buffer, group)
      uuid = SecureRandom.uuid

      buffer << "<ul class=\"code-tab-container #{uuid}\">"
      group.each_with_index do |tab_node, tab_number|
        label = CGI.escapeHTML(code_language_label(tab_node))
        active_tab_class = tab_number.zero? ? "active-tab" : ""
        code_lang_class = code_language_switcher_class(tab_node)

        buffer << "<li class=\"#{active_tab_class} #{code_lang_class}\">"
        buffer << "<a onclick=\"selectTab('#{code_lang_class}', '#{uuid}', #{tab_number})\">#{label}</a>"
        buffer << "</li>"
      end
      buffer << "</ul>"
      buffer << "<ul class=\"code-tab-switcher #{uuid}\">"
    end

    # Splits the code fence into the language and extra info.
    # Removes codeCopyEnabled which is just a flag to enable the copy action button.
    def split_language_fence_info(node)
      fence = node&.fence_info
      return [] if fence.nil? || fence.empty?

      fence.sub(/ codeCopyEnabled=?"?([\ \-\,0-9]*)"?/, "").split(/[\s,]/, 2)
    end

    def using_custom_label?(node)
      split_language_fence_info(node).size > 1
    end

    def code_language(node)
      split_language_fence_info(node).first || "unknown"
    end

    def code_language_label(node)
      split_language_fence_info(node).last || "Code"
    end

    def code_language_switcher_class(node)
      lang = code_language(node)
      return "" if lang == "unknown"

      sanitized = lang.downcase.gsub(/[^a-z0-9_-]/, "-")
      "code_switcher_#{sanitized}"
    end

    def copy_action_enabled?(node)
      node&.fence_info&.include?("codeCopyEnabled") || false
    end

    def code_copy_lines(node)
      fence = node&.fence_info
      return "" unless fence

      fence[/ codeCopyEnabled=?"?([\ \-\,0-9]*)"?/, 1] || ""
    end
  end
end

class Jekyll::Converters::Markdown
  class CommonMarkGhPages
    def initialize(config)
      @cm_options = ::JdvpCodeTabs::OptionsBuilder.build(config)
    end

    def convert(content)
      ::JdvpCodeTabs::BaseTransformer.new(@cm_options).convert(content)
    end
  end

  class JdvpCodeTabsCommonMark < CommonMarkGhPages
    def convert(content)
      ::JdvpCodeTabs::CodeTabsTransformer.new(@cm_options).convert(content)
    end
  end
end

if defined?(Jekyll::Tags::HighlightBlock) && !Jekyll::Tags::HighlightBlock.method_defined?(:render_rouge_without_ghpages_hack)
  class Jekyll::Tags::HighlightBlock
    alias render_rouge_without_ghpages_hack render_rouge
    alias render_without_ghpages_hack render

    def render(context)
      @render_ghpages_hack_context = context
      render_without_ghpages_hack(context)
    end

    def render_rouge(context)
      rendered = render_rouge_without_ghpages_hack(context)

      processor = @render_ghpages_hack_context
        .registers[:site]
        .find_converter_instance(Jekyll::Converters::Markdown)
        .get_processor

      if processor.is_a?(Jekyll::Converters::Markdown::CommonMarkGhPages)
        rendered.gsub!(/\r?\n/, ::JdvpCodeTabs::HIGHLIGHT_NEWLINE_PLACEHOLDER)
      end

      rendered
    end
  end
end

def get_resource_string(site)
  "<link rel=\"stylesheet\" href=\"https://fonts.googleapis.com/css?family=Roboto+Mono\"/>" \
  "<link rel=\"stylesheet\" href=\"#{site.baseurl}/assets/codeblock.css\"/>" \
  "<script src=\"#{site.baseurl}/assets/codeblock.js\"></script>"
end

def add_resource_links_in_html_head(site)
  site_directory = site.in_dest_dir("/")

  Dir.glob("**/*.html", base: site_directory).each do |file_name|
    file_plus_path = File.join(site_directory, file_name)

    next unless File.foreach(file_plus_path).grep(/code_switcher_container_parent/).any?

    if File.foreach(file_plus_path).grep(%r{</head>}).any?
      File.write(file_plus_path, File.read(file_plus_path).sub("</head>", "#{get_resource_string(site)}</head>"))
    elsif File.foreach(file_plus_path).grep(%r{</html>}).any?
      File.write(file_plus_path, File.read(file_plus_path).sub(/(<html[^>]*>)/) { |match| "#{match}<head>#{get_resource_string(site)}</head>" })
    end
  end
end

Jekyll::Hooks.register :site, :post_write do |site|
  assets_dir = site.in_dest_dir("assets/")
  FileUtils.mkdir_p(assets_dir)

  %w[codeblock.css codeblock.js icon_copy.svg icon_theme.svg].each do |asset_name|
    src = File.expand_path("../../assets/#{asset_name}", __FILE__)
    FileUtils.cp(src, File.join(assets_dir, asset_name))
  end

  add_resource_links_in_html_head(site)
end
