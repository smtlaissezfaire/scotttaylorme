#!/usr/bin/env ruby
# frozen_string_literal: true

# Writes _redirects/<slug>.md from project and outbound data.
# GitHub Pages builds in safe mode, so a plugin cannot create these pages.
# Destinations are still read from the data files at build time.
# Usage: ruby script/generate_redirects.rb [--check]

require "date"
require "yaml"

root = File.expand_path("..", __dir__)
check = ARGV.include?("--check")
reserved = %w[assets books failures index podcast podcast-obsession].freeze
slug_pattern = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

projects = YAML.safe_load(File.read(File.join(root, "_data/projects.yml")), permitted_classes: [], aliases: false) || []
outbound = YAML.safe_load(File.read(File.join(root, "_data/outbound.yml")), permitted_classes: [], aliases: false) || []

slugs = []
projects.each do |project|
  slug = project["slug"]
  next if slug.nil? || slug.to_s.empty?
  abort "project #{project["name"]} has a slug but no url" if project["url"].to_s.empty?
  slugs << slug.to_s
end
# Book front matter (asin) for outbound entries with book: <slug>.
def book_front_matter(root, slug)
  path = File.join(root, "_books", "#{slug}.md")
  return nil unless File.exist?(path)
  match = File.read(path).match(/\A---\s*\n(.*?)\n---\s*\n/m)
  match ? (YAML.safe_load(match[1], permitted_classes: [Date], aliases: false) || {}) : {}
end

outbound.each do |item|
  if item["url"].to_s.empty? && item["site_key"].to_s.empty? && item["book"].to_s.empty?
    abort "outbound #{item["slug"]} needs a url, site_key, or book"
  end
  unless item["book"].to_s.empty?
    book = book_front_matter(root, item["book"])
    abort "outbound #{item["slug"]} book #{item["book"]} is not in _books/" if book.nil?
    abort "outbound #{item["slug"]} book #{item["book"]} has no asin" if book["asin"].to_s.empty?
  end
  slugs << item["slug"].to_s
end

duplicates = slugs.group_by(&:itself).select { |_, items| items.length > 1 }.keys
abort "duplicate slugs: #{duplicates.join(", ")}" unless duplicates.empty?

slugs.each do |slug|
  abort "invalid slug: #{slug}" unless slug.match?(slug_pattern)
  abort "slug collides with an existing path: #{slug}" if reserved.include?(slug)
end

projects.each do |project|
  android_slug = project["android_slug"].to_s
  next if android_slug.empty?
  abort "project #{project["name"]} android_slug #{android_slug} is not in _data/outbound.yml" unless outbound.any? { |item| item["slug"].to_s == android_slug }
end

dir = File.join(root, "_redirects")
Dir.mkdir(dir) unless Dir.exist?(dir)

expected = {}
slugs.each do |slug|
  expected[File.join(dir, "#{slug}.md")] = "---\nredirect_slug: #{slug}\n---\n"
end

existing = Dir[File.join(dir, "*.md")]
stale = existing.reject { |path| expected.key?(path) }

if check
  missing = expected.reject { |path, body| File.exist?(path) && File.read(path) == body }
  unless missing.empty? && stale.empty?
    warn "redirect pages are out of date. Run: ruby script/generate_redirects.rb"
    missing.each_key { |path| warn "  missing or changed: #{path.delete_prefix(root + "/")}" }
    stale.each { |path| warn "  stale: #{path.delete_prefix(root + "/")}" }
    abort
  end
  exit 0
end

stale.each { |path| File.delete(path) }
expected.each { |path, body| File.write(path, body) }
puts "wrote #{expected.length} redirect pages"
