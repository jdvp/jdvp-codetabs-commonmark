## jdvp-codetabs-commonmark 

[![Gem Version](https://badge.fury.io/rb/jdvp-codetabs-commonmark.svg)](https://badge.fury.io/rb/jdvp-codetabs-commonmark)

This Jekyll plugin is a CommonMark Markdown converter (backed by [commonmarker] and [Rouge]) that adds tabbed code blocks with light/dark theme switching and copy-to-clipboard support. See [Testing Code Tabs] for a demo!

> Please note that this plugin will not work out of the box with GitHub Pages which only officially supports [these plugins]. I made a guide last year about getting around this [using GitHub Actions], but it may be a bit dated even if the idea is still the same. [My site] itself is generated using GitHub Actions so it can be done for sure with the right configuration.

## Installation

Add the jdvp-codetabs-commonmark gem inside of your `Gemfile`:

```ruby
group :jekyll_plugins do
  gem 'jdvp-codetabs-commonmark'
end
```

Update `_config.yml` to use this plugin as the markdown converter:

```yaml
markdown: JdvpCodeTabsCommonMark
``` 

You can specify CommonMark extensions and options in `_config.yml` using either the legacy array syntax (`extensions: ["table"]`, `options: ["SMART"]`) or native `commonmarker` hashes (`extension`, `parse`, `render`).

If necessary, run bundle install to install the missing gem:

```sh
bundle install
```

## Demo

Please see the following article that demos the features of this plugin: [Testing Code Tabs]. I will keep it as up-to-date as I can.

[commonmarker]: https://github.com/gjtorikian/commonmarker
[Rouge]: https://github.com/rouge-ruby/rouge
[these plugins]: https://pages.github.com/versions/
[Testing Code Tabs]: https://jdvp.me/articles/Testing-Code-Tabs
[using GitHub Actions]: https://jdvp.me/articles/Jekyll-with-GitHub-Actions
[My site]: https://jdvp.me/articles/
