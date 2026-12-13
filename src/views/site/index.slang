- first_entry = true
- if env.request.path != "/"
  - first_entry = false
  .entry.parent-entry.tooltip.tooltip-bottom data-tooltip="Go back to parent directory"
    - parent = parent_path(decoded_path(env))
    a.highlightable.entry-link href="#{url_path(parent, true)}" onclick="event.preventDefault();navigateContent('#{URI.encode_www_form parent, space_to_plus: false}')"
      i.fas.fa-fw.fa-arrow-left
      .content.mono
        = get_prev_folder(env.request.path)
- files.each do |file|
  - lnk = "#{file.basename}/"
  div class="entry #{"line" unless first_entry}"
    - first_entry = false
    - if file.directory?
      a.highlightable.entry-link href="#{URI.encode_path_segment file.basename}/" onclick="event.preventDefault();navigateContent('#{URI.encode_www_form lnk, space_to_plus: false}')"
        i.fas.fa-fw.fa-folder
        .content.mono
          = file.basename
    - else
      .entry-link
        i.fas.fa-fw class=file.icon
        .space-between.mono
          .content
            = file.basename
          .size-badge
            = file.size.humanize_bytes
    a.entry-button.highlightable.tooltip.tooltip-bottom download="" data-tooltip="Download entry" href="/.zip?files=#{URI.encode_www_form file.path, space_to_plus: false}"
      i.fas.fa-fw.fa-download
    .entry-button.highlightable.tooltip.tooltip-bottom data-tooltip="Add to cart" onclick="event.preventDefault();addCart('#{URI.encode_www_form file.path, space_to_plus: false}');"
      i.fas.fa-fw.fa-cart-plus
