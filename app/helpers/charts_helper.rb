module ChartsHelper
  # Renders a dependency-free inline SVG area chart from a numeric series.
  # `x_values` (e.g. cumulative distance) positions points along the x-axis;
  # without it, points are evenly spaced by index.
  def svg_area_chart(values, x_values: nil, height: 130, stroke: "#0ea5e9", fill: "rgba(14,165,233,0.14)")
    width = 760
    series = values.map { |v| v.nil? ? nil : v.to_f }
    present = series.compact
    return content_tag(:p, "Not enough data to chart.", class: "text-sm text-stone-400") if present.size < 2

    min = present.min
    max = present.max
    span = (max - min).abs < 1e-9 ? 1.0 : (max - min)

    xs = x_values&.map { |x| x.nil? ? nil : x.to_f }
    xvals = xs&.compact
    xmin = xvals&.min
    xspan = xvals ? ((xvals.max - xvals.min).abs < 1e-9 ? 1.0 : (xvals.max - xvals.min)) : nil
    pad = 6

    coords = series.each_index.filter_map do |i|
      v = series[i]
      next if v.nil?
      next if xs && xs[i].nil? # keep a single x coordinate system

      x = if xs && xs[i]
        ((xs[i] - xmin) / xspan) * width
      else
        (i.to_f / (series.size - 1)) * width
      end
      y = height - pad - (((v - min) / span) * (height - (2 * pad)))
      [ x.round(1), y.round(1) ]
    end
    return content_tag(:p, "Not enough data to chart.", class: "text-sm text-stone-400") if coords.size < 2

    line = coords.map { |x, y| "#{x},#{y}" }.join(" ")
    area = "#{coords.first[0]},#{height} #{line} #{coords.last[0]},#{height}"

    content_tag(:svg, class: "w-full", viewBox: "0 0 #{width} #{height}",
                      preserveAspectRatio: "none", role: "img", style: "height:#{height}px") do
      safe_join([
        tag.polygon(points: area, fill: fill),
        tag.polyline(points: line, fill: "none", stroke: stroke, "stroke-width": 2.5,
                     "stroke-linejoin": "round", "stroke-linecap": "round", "vector-effect": "non-scaling-stroke")
      ])
    end
  end

  # Normalized point fractions (x and y in 0..1, y measured from the top) for a
  # series aligned to x_values, matching svg_area_chart's geometry so an overlaid
  # crosshair/dot lines up with the rendered line. Used for hover interactivity.
  def chart_fractions(values, x_values, height: 130, pad: 6)
    series = values.map { |v| v.nil? ? nil : v.to_f }
    present = series.compact
    return [] if present.size < 2

    min = present.min
    max = present.max
    span = (max - min).abs < 1e-9 ? 1.0 : (max - min)

    xs = x_values&.map { |x| x.nil? ? nil : x.to_f }
    xvals = xs&.compact
    xmin = xvals&.min
    xspan = xs ? ((xvals.max - xvals.min).abs < 1e-9 ? 1.0 : (xvals.max - xvals.min)) : (series.size - 1).to_f

    series.each_index.filter_map do |i|
      v = series[i]
      next if v.nil?
      next if xs && xs[i].nil?

      xf = xs && xs[i] ? (xs[i] - xmin) / xspan : (series.size <= 1 ? 0.0 : i.to_f / (series.size - 1))
      yf = (height - pad - (((v - min) / span) * (height - (2 * pad)))) / height
      { i: i, x: xf.round(4), y: yf.round(4) }
    end
  end

  # A compact bar sparkline, e.g. weekly distance on the dashboard. When
  # `labels` is given (one per value), each bar gets a native SVG `<title>` so
  # hovering shows that bar's value as a tooltip.
  def svg_bar_chart(values, height: 64, color: "#0ea5e9", labels: nil)
    nums = values.map(&:to_f)
    return content_tag(:p, "—", class: "text-sm text-stone-400") if nums.empty?

    max = [ nums.max, 1.0 ].max
    count = nums.size
    gap = 4
    width = 360
    bar_w = [ (width - (gap * (count - 1))).to_f / count, 1 ].max
    slot = bar_w + gap

    bars = nums.each_with_index.map do |v, i|
      h = (v / max) * (height - 4)
      x = i * slot
      y = height - h
      tag.rect(x: x.round(1), y: y.round(1), width: bar_w.round(1), height: h.round(1), rx: 2, fill: color)
    end

    # Transparent full-height hit areas keep every column hoverable — including
    # weeks with a zero (or near-zero) bar that would be too small to target.
    hits = Array(labels).each_index.map do |i|
      tag.rect(x: (i * slot).round(1), y: 0, width: slot.round(1), height: height,
               fill: "transparent", style: "pointer-events:all") do
        tag.title(labels[i])
      end
    end

    content_tag(:svg, class: "w-full", viewBox: "0 0 #{width} #{height}",
                      preserveAspectRatio: "none", role: "img", style: "height:#{height}px") do
      safe_join(bars + hits)
    end
  end
end
