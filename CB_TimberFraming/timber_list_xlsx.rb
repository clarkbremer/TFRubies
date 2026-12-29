# encoding: UTF-8
#
# timber_list_xlsx.rb - the Excel timber list, written directly as an .xlsx file
#
# Used by CB_TF.make_timber_list when the file format is Excel. Same sheets as
# before (Details, Tally, Tally by Tag), with live formulas, but:
#   * no Excel automation: much faster, and Excel does not need to be installed
#     (works on Windows and Mac),
#   * asks where to save the file and offers to open it afterwards.
# Timbers are measured and grouped by CB_TF.collect_timber_lists / TimberList.
require 'sketchup.rb'
Sketchup.require File.join(File.dirname(__FILE__), "xlsx_writer")

module CB_TF
  module TimberListXlsx
    F = CB_TF::Xlsx::Formula unless defined?(F)

    # ---------------------------------------------------------------
    # Export
    # ---------------------------------------------------------------
    def self.export
      model = Sketchup.active_model
      dir   = model.path.empty? ? '' : File.dirname(model.path)
      file  = UI.savepanel('Save Timber List', dir, 'timber_list.xlsx')
      return unless file

      file = File.join(File.dirname(file), File.basename(file, '.*') + '.xlsx')

      settings = {
        min_extra: Sketchup.read_default('TF', 'min_extra_timber_length', '24').to_i,
        metric:    Sketchup.read_default('TF', 'metric', 0).to_i == 1,
        roundup:   Sketchup.read_default('TF', 'roundup', 0).to_i == 1,
        by_tag:    Sketchup.read_default('TF', 'list_by_tag', 0) == 1
      }
      lists = collect(model, settings)
      warn_duplicates(lists[:named])

      Sketchup.status_text = 'Writing timber list...'
      book = build(model, lists, settings)
      begin
        book.save(file)
      rescue SystemCallError
        UI.messagebox("Could not write the file (is it open in Excel?).\nClose it and export again.")
        return
      end
      Sketchup.status_text = ''
      CB_TF.debug("Timber list saved as: #{file}")

      if UI.messagebox("Timber list saved:\n#{file}\n\nOpen it now?", MB_YESNO) == IDYES
        UI.openURL(file_url(file))
      end
    rescue StandardError => e
      CB_TF.debug("Timber list: #{e.class}: #{e.message}\n#{e.backtrace&.first(8)&.join("\n")}")
      UI.messagebox("Error creating timber list:\n#{e.message}")
    ensure
      model.definitions.purge_unused if model
    end

    # file:/// URL for a Windows (C:\\dir\\f.xlsx) or Mac (/Users/dir/f.xlsx) path.
    def self.file_url(path)
      path = path.tr('\\', '/').sub(%r{\A/+}, '')
      'file:///' + path.gsub('%', '%25').gsub(' ', '%20').gsub('#', '%23')
    end

    # Same lists as the CSV / Text formats use.
    def self.collect(model, s)
      lists = {}
      cl, ul, nl = CB_TF.collect_timber_lists(s[:min_extra], s[:metric], s[:roundup])
      lists[:tally], lists[:unnamed], lists[:named] = cl, ul, nl

      if s[:by_tag]
        by_tag = {}
        model.active_entities.grep(Sketchup::ComponentInstance) do |timber|
          next if timber.hidden? || !timber.layer.visible?

          (by_tag[timber.layer.name] ||= CB_TF::TimberList.new)
            .add(timber, s[:min_extra], s[:metric], s[:roundup])
        end
        by_tag.each_value(&:condense!)
        lists[:by_tag] = by_tag
      end
      lists
    end

    def self.warn_duplicates(named)
      dups = []
      named.each { |ct| dups << ct.name if ct.count > 1 }
      return if dups.empty?

      UI.messagebox("Warning: Duplicate Named Timber(s):\n#{dups.join("\n")}\n" \
                    'Dimensions will not be correct in list.')
    end

    # ---------------------------------------------------------------
    # Workbook
    # ---------------------------------------------------------------
    def self.build(model, lists, s)
      metric = s[:metric]
      info = {
        company: Sketchup.read_default('TF', 'company_name', 'Company Name').to_s,
        project: model.title,
        date:    Time.now.strftime('Created on: %m/%d/%Y')
      }
      book = CB_TF::Xlsx::Workbook.new
      fill_details(book.add_sheet('Details'), lists, metric, info)
      fill_tally(book.add_sheet('Tally'), lists[:tally], metric, info)
      fill_tally_by_tag(book.add_sheet('Tally by Tag'), lists[:by_tag], metric, info) if lists[:by_tag]
      book
    end

    def self.title_block(ws, title, info)
      ws.set(1, 1, info[:company], italic: true, size: 14)
      ws.set(2, 1, title, bold: true, size: 14)
      ws.set(4, 1, 'Project: ')
      ws.set(4, 2, info[:project], bold: true)
      ws.set(5, 1, info[:date])
    end

    def self.headers(ws, row, values, right_from)
      values.each do |col, text|
        ws.set(row, col, text, bold: true, halign: col >= right_from ? 'right' : nil)
      end
    end

    # Metric: dimensions are in mm.
    def self.length_columns(metric)
      metric ? ['L(mm)', 'L(m)', 'V(m3)'] : ['L(ft)', 'L(in)', 'BF']
    end

    def self.fill_details(ws, lists, metric, info)
      { 1 => 20, 2 => 5, 3 => 5, 4 => 5, 5 => 7, 6 => 7, 7 => 10, 8 => 10 }.each { |c, w| ws.width(c, w) }
      fmt = {
        5 => metric ? '0' : nil,
        6 => metric ? '0.000' : nil,
        7 => metric ? '0.000' : '0.00',
        8 => '0.0'
      }
      cell = ->(row, col, value) { ws.set(row, col, value, fmt[col] ? { numfmt: fmt[col] } : nil) }
      title_block(ws, 'Timber Materials List', info)
      l1, l2, vol = length_columns(metric)
      section = { bold: true, italic: true, size: 14 }

      # Timbers (named): one row per timber
      row = 7
      ws.set(row, 1, 'Timbers', section)
      row += 1
      headers(ws, row, { 1 => 'Name', 3 => 'W', 4 => 'D', 5 => l1, 6 => l2, 7 => vol, 8 => 'DoD' }, 3)
      row += 1
      top = row
      lists[:named].each do |ct|
        ct.count.times do
          ws.set(row, 1, ct.name)
          ws.set(row, 3, ct.w)
          ws.set(row, 4, ct.d)
          cell[row, 5, ct.ft]
          cell[row, 6, metric ? ct.l / 1000.0 : ct.l]
          cell[row, 7, F.new(metric ? "(C#{row}*D#{row}*E#{row})/1000000000" : "(C#{row}*D#{row}*E#{row})/12")]
          cell[row, 8, ct.dod]
          row += 1
        end
      end
      unless top == row
        ws.set(row, 1, 'Total', italic: true)
        ws.set(row, 2, F.new("COUNTA(A#{top}:A#{row - 1})"), italic: true)
        ws.set(row, 7, F.new("SUM(G#{top}:G#{row - 1})"), italic: true, numfmt: fmt[7])
        ws.set(row, 8, F.new("SUM(H#{top}:H#{row - 1})"), italic: true, numfmt: fmt[8])
      end
      total1 = row

      # Scantlings (unnamed): grouped with quantity
      row += 2
      ws.set(row, 1, 'Scantlings', section)
      row += 1
      headers(ws, row, { 1 => 'Name', 2 => 'Qty', 3 => 'W', 4 => 'D', 5 => l1, 6 => l2, 7 => vol, 8 => 'DoD' }, 2)
      row += 1
      top = row
      lists[:unnamed].each do |ct|
        ws.set(row, 1, ct.name)
        ws.set(row, 2, ct.count)
        ws.set(row, 3, ct.w)
        ws.set(row, 4, ct.d)
        cell[row, 5, ct.ft]
        cell[row, 6, metric ? ct.l / 1000.0 : ct.l]
        cell[row, 7, F.new(metric ? "(B#{row}*C#{row}*D#{row}*E#{row})/1000000000" : "(B#{row}*C#{row}*D#{row}*E#{row})/12")]
        cell[row, 8, ct.dod * ct.count]
        row += 1
      end
      unless top == row
        ws.set(row, 1, 'Total', italic: true)
        ws.set(row, 2, F.new("SUM(B#{top}:B#{row - 1})"), italic: true)
        ws.set(row, 7, F.new("SUM(G#{top}:G#{row - 1})"), italic: true, numfmt: fmt[7])
        ws.set(row, 8, F.new("SUM(H#{top}:H#{row - 1})"), italic: true, numfmt: fmt[8])
      end
      total2 = row

      row += 2
      ws.set(row, 1, 'GrandTotal', italic: true)
      ws.set(row, 2, F.new("B#{total1}+B#{total2}"), italic: true)
      ws.set(row, 7, F.new("G#{total1}+G#{total2}"), italic: true, numfmt: fmt[7])
      ws.set(row, 8, F.new("H#{total1}+H#{total2}"), italic: true, numfmt: fmt[8])
    end

    def self.fill_tally(ws, tally, metric, info)
      { 1 => 10, 2 => 5, 3 => 5, 4 => 5, 5 => 7, 6 => 7, 7 => 10 }.each { |c, w| ws.width(c, w) }
      len_fmt = metric ? '0.000' : nil
      vol_fmt = metric ? '0.000' : '0.00'
      title_block(ws, 'Timber Tally', info)

      spare_row = 6
      ws.set(spare_row, 9, 'Spares:')
      ws.set(spare_row, 10, 0.2, numfmt: '0%')
      spare = "$J$#{spare_row}"

      row = spare_row + 2
      ws.set(row, 2, 'NEEDED', size: 16)
      ws.set(row, 12, 'ORDERED', size: 16)
      row += 1
      l, vol = metric ? ['L(m)', 'V(m3)'] : ['L(ft)', 'BF']
      headers(ws, row, { 2 => 'Qty', 3 => 'W', 4 => 'D', 5 => l, 7 => vol, 9 => 'Suggested', 10 => 'Actual',
                         12 => 'Qty', 13 => 'W', 14 => 'D', 15 => l, 17 => vol }, 2)
      row += 1
      top = row
      tally.each do |ct|
        length = metric ? ct.ft / 1000.0 : ct.ft
        ws.set(row, 2, ct.count)
        ws.set(row, 3, ct.w)
        ws.set(row, 4, ct.d)
        ws.set(row, 5, length, len_fmt && { numfmt: len_fmt })
        ws.set(row, 7, F.new(metric ? "(B#{row}*C#{row}*D#{row}*E#{row})/1000000" : "(B#{row}*C#{row}*D#{row}*E#{row})/12"),
               numfmt: vol_fmt)
        ws.set(row, 9, F.new("ROUND(B#{row}*#{spare},0)"))
        ws.set(row, 10, (ct.count * 0.2).round) # "Actual": a value you can change
        ws.set(row, 12, F.new("B#{row}+J#{row}"))
        ws.set(row, 13, ct.w)
        ws.set(row, 14, ct.d)
        ws.set(row, 15, length, len_fmt && { numfmt: len_fmt })
        ws.set(row, 17, F.new(metric ? "(L#{row}*M#{row}*N#{row}*O#{row})/1000000" : "(L#{row}*M#{row}*N#{row}*O#{row})/12"),
               numfmt: vol_fmt)
        row += 1
      end
      unless top == row
        ws.set(row, 1, 'Total', italic: true)
        { 2 => 'B', 7 => 'G', 9 => 'I', 10 => 'J', 12 => 'L', 17 => 'Q' }.each do |col, letter|
          style = { italic: true }
          style[:numfmt] = vol_fmt if [7, 17].include?(col)
          ws.set(row, col, F.new("SUM(#{letter}#{top}:#{letter}#{row - 1})"), style)
        end
      end
      row += 1
      ws.set(row, 17, F.new("G#{row - 1}*(1+#{spare})"), numfmt: vol_fmt)
      row += 1
      ws.set(row, 17, F.new("Q#{row - 1}-Q#{row - 2}"), numfmt: '0.00;[Red]0.00')
    end

    def self.fill_tally_by_tag(ws, by_tag, metric, info)
      { 1 => 10, 2 => 5, 3 => 5, 4 => 5, 5 => 7, 6 => 7, 7 => 10 }.each { |c, w| ws.width(c, w) }
      len_fmt = metric ? '0.000' : nil
      vol_fmt = metric ? '0.000' : '0.00'
      title_block(ws, 'Timber Tally by Tag', info)
      l, vol = metric ? ['L(m)', 'V(m3)'] : ['L(ft)', 'BF']
      row = 7
      { 2 => 'Qty', 3 => 'W', 4 => 'D', 5 => l, 7 => vol }.each do |col, text|
        ws.set(row, col, text, bold: true, size: 14, halign: 'right')
      end
      row += 1
      by_tag.each do |tag, list|
        ws.set(row, 1, tag, size: 14)
        row += 1
        top = row
        list.each do |ct|
          ws.set(row, 2, ct.count)
          ws.set(row, 3, ct.w)
          ws.set(row, 4, ct.d)
          ws.set(row, 5, metric ? ct.ft / 1000.0 : ct.ft, len_fmt && { numfmt: len_fmt })
          ws.set(row, 7, F.new(metric ? "(B#{row}*C#{row}*D#{row}*E#{row})/1000000" : "(B#{row}*C#{row}*D#{row}*E#{row})/12"),
                 numfmt: vol_fmt)
          row += 1
        end
        unless top == row
          ws.set(row, 1, 'Total', italic: true)
          ws.set(row, 2, F.new("SUM(B#{top}:B#{row - 1})"), italic: true)
          ws.set(row, 7, F.new("SUM(G#{top}:G#{row - 1})"), italic: true, numfmt: vol_fmt)
        end
        row += 2
      end
    end
  end
end
