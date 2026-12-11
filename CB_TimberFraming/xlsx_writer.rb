# encoding: UTF-8
#
# xlsx_writer.rb - minimal .xlsx writer (no Excel needed)
#
# Writes Office Open XML spreadsheets directly: values, formulas, basic styles,
# column widths, merged cells and frozen panes.
#
# Formulas are given in Excel's invariant (English) syntax: SUM, ROUNDUP, comma
# as argument separator and dot as decimal separator. Excel shows them in the
# user's own language (e.g. SOM in Dutch Excel) and recalculates on open.
require 'zlib'

module CB_TF
  module Xlsx
    # A cell value that is a formula. Text without the leading "=".
    # Defined only once: re-loading this file (e.g. by DevLoader) must not create a
    # second Formula class, or formulas made with the old one would be written as text.
    Formula = Struct.new(:text) unless defined?(Formula)

    def self.col_name(col)
      name = +''
      while col > 0
        col, rem = (col - 1).divmod(26)
        name.prepend((65 + rem).chr)
      end
      name
    end

    def self.ref(row, col, absolute: false)
      d = absolute ? '$' : ''
      "#{d}#{col_name(col)}#{d}#{row}"
    end

    # Sheet name quoted for use in a formula: 'My sheet'!A1
    def self.sheet_ref(sheet_name, row, col, absolute: false)
      "'#{sheet_name.gsub("'", "''")}'!#{ref(row, col, absolute: absolute)}"
    end

    def self.esc(text)
      text.to_s.encode('UTF-8', invalid: :replace, undef: :replace)
          .gsub(/[\x00-\x08\x0B\x0C\x0E-\x1F]/, '')
          .gsub(/[&<>"]/, '&' => '&amp;', '<' => '&lt;', '>' => '&gt;', '"' => '&quot;')
    end

    def self.number(value)
      value.is_a?(Float) ? format('%.15g', value) : value.to_s
    end

    # ---------------------------------------------------------------
    # Styles: pass a hash, get a style index. Options:
    #   bold: true, italic: true, size: 14, color: 'RRGGBB', fill: 'RRGGBB',
    #   border: :thin | :thick_bottom, numfmt: '0.00',
    #   halign: 'center', valign: 'top', wrap: true
    # ---------------------------------------------------------------
    class Styles
      BUILTIN_NUMFMTS = { 'General' => 0, '0' => 1, '0.00' => 2, '#,##0.00' => 4, '@' => 49 }.freeze

      def initialize
        @fonts   = [font_xml({})]
        @fills   = ['<fill><patternFill patternType="none"/></fill>',
                    '<fill><patternFill patternType="gray125"/></fill>']
        @borders = [border_xml(nil)]
        @numfmts = {}
        @xfs     = ['<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>']
        @cache   = {}
      end

      def id(opts)
        return 0 if opts.nil? || opts.empty?

        key = opts.to_a.sort_by { |k, _| k.to_s }.inspect
        @cache[key] ||= begin
          font   = index_of(@fonts, font_xml(opts))
          fill   = opts[:fill] ? index_of(@fills, fill_xml(opts[:fill])) : 0
          border = opts[:border] ? index_of(@borders, border_xml(opts[:border])) : 0
          numfmt = numfmt_id(opts[:numfmt] || 'General')
          align  = align_xml(opts)
          @xfs << %(<xf numFmtId="#{numfmt}" fontId="#{font}" fillId="#{fill}" borderId="#{border}" xfId="0" ) +
                  %(applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">#{align}</xf>)
          @xfs.size - 1
        end
      end

      def to_xml
        numfmts = @numfmts.map { |code, i| %(<numFmt numFmtId="#{i}" formatCode="#{Xlsx.esc(code)}"/>) }
        xml = +%(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n)
        xml << %(<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">)
        xml << %(<numFmts count="#{numfmts.size}">#{numfmts.join}</numFmts>) unless numfmts.empty?
        xml << %(<fonts count="#{@fonts.size}">#{@fonts.join}</fonts>)
        xml << %(<fills count="#{@fills.size}">#{@fills.join}</fills>)
        xml << %(<borders count="#{@borders.size}">#{@borders.join}</borders>)
        xml << %(<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>)
        xml << %(<cellXfs count="#{@xfs.size}">#{@xfs.join}</cellXfs>)
        xml << %(<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>)
        xml << %(</styleSheet>)
      end

      private

      def index_of(list, xml)
        list.index(xml) || (list << xml).size - 1
      end

      def numfmt_id(code)
        BUILTIN_NUMFMTS[code] || (@numfmts[code] ||= 164 + @numfmts.size)
      end

      def font_xml(opts)
        bold  = opts[:bold] ? '<b/>' : ''
        bold += '<i/>' if opts[:italic]
        color = opts[:color] ? %(<color rgb="FF#{opts[:color]}"/>) : ''
        %(<font>#{bold}<sz val="#{opts[:size] || 11}"/>#{color}<name val="Calibri"/><family val="2"/></font>)
      end

      def fill_xml(rgb)
        %(<fill><patternFill patternType="solid"><fgColor rgb="FF#{rgb}"/><bgColor indexed="64"/></patternFill></fill>)
      end

      def border_xml(kind)
        side = ->(name, style) { style ? %(<#{name} style="#{style}"><color auto="1"/></#{name}>) : "<#{name}/>" }
        case kind
        when :thin
          "<border>#{side['left', 'thin']}#{side['right', 'thin']}#{side['top', 'thin']}#{side['bottom', 'thin']}<diagonal/></border>"
        when :thick_bottom
          "<border>#{side['left', nil]}#{side['right', nil]}#{side['top', nil]}#{side['bottom', 'thick']}<diagonal/></border>"
        else
          '<border><left/><right/><top/><bottom/><diagonal/></border>'
        end
      end

      def align_xml(opts)
        attrs = []
        attrs << %(horizontal="#{opts[:halign]}") if opts[:halign]
        attrs << %(vertical="#{opts[:valign]}") if opts[:valign]
        attrs << 'wrapText="1"' if opts[:wrap]
        attrs.empty? ? '' : "<alignment #{attrs.join(' ')}/>"
      end
    end

    # ---------------------------------------------------------------
    # Sheet
    # ---------------------------------------------------------------
    class Sheet
      attr_reader :name

      def initialize(name, styles)
        @name   = name
        @styles = styles
        @cells  = {} # row => { col => [value, style_id] }
        @merges = []
        @widths = {}
        @freeze = nil
      end

      # value: String, Numeric, true/false, nil or Xlsx::Formula
      def set(row, col, value, style = nil)
        (@cells[row] ||= {})[col] = [value, @styles.id(style)]
      end

      # Applies a style to every cell of a range (keeps existing values).
      def style_range(r1, c1, r2, c2, style)
        sid = @styles.id(style)
        (r1..r2).each do |r|
          (c1..c2).each do |c|
            cell = (@cells[r] ||= {})[c]
            cell ? cell[1] = sid : @cells[r][c] = [nil, sid]
          end
        end
      end

      def merge(r1, c1, r2, c2)
        return if r1 == r2 && c1 == c2

        @merges << "#{Xlsx.ref(r1, c1)}:#{Xlsx.ref(r2, c2)}"
      end

      def width(col, chars)
        @widths[col] = chars
      end

      # Freeze everything above `row` and left of `col` (1-based, first unfrozen cell).
      def freeze(row, col = 1)
        @freeze = [row, col]
      end

      def to_xml(selected: false)
        xml = +%(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n)
        xml << %(<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" )
        xml << %(xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">)
        xml << %(<sheetViews><sheetView workbookViewId="0"#{selected ? ' tabSelected="1"' : ''}>#{pane_xml}</sheetView></sheetViews>)
        xml << %(<sheetFormatPr defaultRowHeight="15"/>)
        unless @widths.empty?
          xml << '<cols>'
          @widths.sort.each { |c, w| xml << %(<col min="#{c}" max="#{c}" width="#{w}" customWidth="1"/>) }
          xml << '</cols>'
        end
        xml << '<sheetData>'
        @cells.keys.sort.each do |r|
          xml << %(<row r="#{r}">)
          @cells[r].keys.sort.each { |c| xml << cell_xml(r, c, *@cells[r][c]) }
          xml << '</row>'
        end
        xml << '</sheetData>'
        unless @merges.empty?
          xml << %(<mergeCells count="#{@merges.size}">)
          @merges.each { |m| xml << %(<mergeCell ref="#{m}"/>) }
          xml << '</mergeCells>'
        end
        xml << %(<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>)
        xml << '</worksheet>'
      end

      private

      def pane_xml
        return '' unless @freeze

        row, col = @freeze
        attrs = []
        attrs << %(xSplit="#{col - 1}") if col > 1
        attrs << %(ySplit="#{row - 1}") if row > 1
        return '' if attrs.empty?

        pane = row > 1 && col > 1 ? 'bottomRight' : (row > 1 ? 'bottomLeft' : 'topRight')
        %(<pane #{attrs.join(' ')} topLeftCell="#{Xlsx.ref(row, col)}" activePane="#{pane}" state="frozen"/>) +
          %(<selection pane="#{pane}"/>)
      end

      def cell_xml(row, col, value, sid)
        r = Xlsx.ref(row, col)
        s = sid.zero? ? '' : %( s="#{sid}")
        case value
        when nil
          %(<c r="#{r}"#{s}/>)
        when Formula
          %(<c r="#{r}"#{s}><f>#{Xlsx.esc(value.text)}</f></c>)
        when true, false
          %(<c r="#{r}"#{s} t="b"><v>#{value ? 1 : 0}</v></c>)
        when Numeric
          return %(<c r="#{r}"#{s}/>) if value.is_a?(Float) && !value.finite?

          %(<c r="#{r}"#{s}><v>#{Xlsx.number(value)}</v></c>)
        else
          %(<c r="#{r}"#{s} t="inlineStr"><is><t xml:space="preserve">#{Xlsx.esc(value)}</t></is></c>)
        end
      end
    end

    # ---------------------------------------------------------------
    # Workbook
    # ---------------------------------------------------------------
    class Workbook
      def initialize
        @styles = Styles.new
        @sheets = []
      end

      def add_sheet(name)
        clean = name.to_s.gsub(%r{[\[\]:*?/\\]}, '_')[0, 31]
        sheet = Sheet.new(clean, @styles)
        @sheets << sheet
        sheet
      end

      def save(path)
        Zip.write(path, entries)
      end

      private

      def entries
        n = @sheets.size
        list = []
        list << ['[Content_Types].xml', content_types(n)]
        list << ['_rels/.rels', root_rels]
        list << ['xl/workbook.xml', workbook_xml]
        list << ['xl/_rels/workbook.xml.rels', workbook_rels(n)]
        list << ['xl/styles.xml', @styles.to_xml]
        @sheets.each_with_index do |sheet, i|
          list << ["xl/worksheets/sheet#{i + 1}.xml", sheet.to_xml(selected: i.zero?)]
        end
        list
      end

      def content_types(n)
        sheets = (1..n).map do |i|
          %(<Override PartName="/xl/worksheets/sheet#{i}.xml" ) +
            %(ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>)
        end
        %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) +
          %(<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">) +
          %(<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>) +
          %(<Default Extension="xml" ContentType="application/xml"/>) +
          %(<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>) +
          %(<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>) +
          sheets.join + '</Types>'
      end

      def root_rels
        %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) +
          %(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">) +
          %(<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>) +
          '</Relationships>'
      end

      def workbook_xml
        sheets = @sheets.each_with_index.map do |s, i|
          %(<sheet name="#{Xlsx.esc(s.name)}" sheetId="#{i + 1}" r:id="rId#{i + 1}"/>)
        end
        %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) +
          %(<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ) +
          %(xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">) +
          %(<bookViews><workbookView activeTab="0"/></bookViews>) +
          %(<sheets>#{sheets.join}</sheets>) +
          %(<calcPr calcId="191029" fullCalcOnLoad="1"/>) +
          '</workbook>'
      end

      def workbook_rels(n)
        rels = (1..n).map do |i|
          %(<Relationship Id="rId#{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet#{i}.xml"/>)
        end
        rels << %(<Relationship Id="rId#{n + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>)
        %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n) +
          %(<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">#{rels.join}</Relationships>)
      end
    end

    # ---------------------------------------------------------------
    # Minimal ZIP writer (deflate), enough for .xlsx files.
    # ---------------------------------------------------------------
    module Zip
      def self.write(path, entries)
        time, date = dos_time(Time.now)
        central = []
        File.open(path, 'wb') do |f|
          entries.each do |name, data|
            data   = data.to_s.b
            name_b = name.b
            crc    = Zlib.crc32(data)
            z      = Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS)
            comp   = z.deflate(data, Zlib::FINISH)
            z.close
            offset = f.pos
            f.write([0x04034b50, 20, 0, 8, time, date, crc, comp.bytesize, data.bytesize,
                     name_b.bytesize, 0].pack('VvvvvvVVVvv'))
            f.write(name_b)
            f.write(comp)
            central << [0x02014b50, 20, 20, 0, 8, time, date, crc, comp.bytesize, data.bytesize,
                        name_b.bytesize, 0, 0, 0, 0, 0, offset].pack('VvvvvvvVVVvvvvvVV') + name_b
          end
          start = f.pos
          central.each { |c| f.write(c) }
          f.write([0x06054b50, 0, 0, central.size, central.size, f.pos - start, start, 0].pack('VvvvvVVv'))
        end
      end

      def self.dos_time(t)
        [(t.hour << 11) | (t.min << 5) | (t.sec / 2),
         ((t.year - 1980) << 9) | (t.month << 5) | t.day]
      end
    end
  end
end
