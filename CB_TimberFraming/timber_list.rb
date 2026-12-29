Sketchup.require File.join(File.dirname(__FILE__), "timber_list_xlsx")

module CB_TF
  ##########################################################
  ##  Make Timber List
  ##
  ##  load "G:/My Drive/TF/Sketchup/Rubies/CB_TimberFraming/CB_TimberFraming/timber_list.rb"
  ##  Helper Classes:
  ##
  class CountedTimber
    def initialize(id, name, count, w, d, l, ft, dod)
      @id = id
      @name = name
      @count = count
      @w = w
      @d = d
      @l = l
      @ft = ft
      @dod = dod
    end
    attr_reader :id, :name, :count, :w, :d, :l, :ft, :dod
    attr_writer :id, :name, :count, :w, :d, :l, :ft, :dod
  end

  class TimberList
    def initialize
      @list = Array.new
    end

    def add(timber, min_extra_timber_length, metric, roundup)
      tdims = Array.new #Timber dimenions
      if timber.name == "" then
        name = timber.definition.name
      else
        name = timber.name
      end
      dod = timber.definition.get_attribute(JAD, "DoD", 0.0)
      duplicate = false
      @list.each do |ct|
          if ct.name == name
          ct.count = ct.count + 1
          duplicate = true
          break
        end
      end
      unless duplicate
        CB_TF.get_dimensions(timber, min_extra_timber_length, metric, roundup, tdims)
          ct = CountedTimber.new(timber.persistent_id, name, 1, tdims[0], tdims[1], tdims[2], tdims[3], dod)
        @list.push(ct)
      end
    end

    def each
      @list.each {|ct| yield ct}
    end

    def length
      @list.length
    end

    def count
      @list.length
    end

    def [](index)
      @list[index]
    end

    def first
      @list.first
    end

    def sort!
      CB_TF.debug("sorting")
        @list.sort! do |a,b|
        if a.w != b.w then
          b.w <=> a.w
        elsif a.d != b.d then
          b.d <=> a.d
        elsif a.l != b.l then
          b.l <=> a.l
        elsif a.name != b.name then
          a.name <=> b.name
        else
          a.count <=> b.count
        end
      end
    end

    def condense!
      self.sort!
      victims = Array.new
      p = nil    # previous item
      @list.each do |t|
        if p
          if (t.w == p.w) and (t.d == p.d) and (t.ft == p.ft)
            p.count += t.count
            victims.push(t)
          else
            p = t
          end
        else # first time through
          p = t
        end
      end
      victims.each { |v| @list.delete(v)}
    end

    def set_list(l)
      @list = l
    end

    def get_list
      return @list
    end

    def +(other)
      n = TimberList.new()
      n.set_list(@list + other.get_list)
      return n
    end
  end

  def CB_TF.collect_timber_lists(min_extra_timber_length, metric, roundup)
    # Collect all the info from the model
    cl = TimberList.new  # all timbers for condensed list
    ul = TimberList.new  # unnamed timbers
    nl = TimberList.new  # named timbers

    model = Sketchup.active_model
    timber_total = model.entities.grep(Sketchup::ComponentInstance).count

    timber_count=0
    model.active_entities.grep(Sketchup::ComponentInstance) do |timber|
      next if timber.hidden?
      next if not timber.layer.visible?
      if timber.name == ""
        # Unnamed Timbers
        # puts "adding unnamed timber: #{timber.definition.name}"
        ul.add(timber, min_extra_timber_length, metric, roundup)
      else
        # Named timbers.  Assume they're unique
        # puts "adding named timber: #{timber.name}"
        nl.add(timber, min_extra_timber_length, metric, roundup)
      end 
      cl.add(timber, min_extra_timber_length, metric, roundup)   # all timbers
      timber_count = timber_count+1
      #print(timber_count.to_s + " timbers added\n");
    end

    CB_TF.debug("sorting")
    nl.sort!
    ul.sort!
    CB_TF.debug("condensing")
    cl.condense!
    CB_TF.debug("collected #{nl.count} timbers, #{ul.count} scantlings, #{cl.count} unique sizes")

    return cl, ul, nl
  end

  def CB_TF.make_timber_list
    begin
      model = Sketchup.active_model
      path = File.dirname(model.path)
      file_format = Sketchup.read_default("TF", "list_file_format", "C")
      tally_by_tag = Sketchup.read_default("TF", "list_by_tag", 0) == 1
      case file_format
      when "X"
        # Excel: written directly as an .xlsx file (see timber_list_xlsx.rb)
        CB_TF::TimberListXlsx.export
        return
      when "C", "T"
        case file_format
        when "C"
          tl_file_name = UI.savepanel("Save Timber List", path,"timber_list.csv")
        when "T"
          tl_file_name = UI.savepanel("Save Timber List", path,"timber_list.txt")
        end  
        if tl_file_name
          while tl_file_name.index("\\")
            tl_file_name["\\"]="/"
          end
        end
        if tl_file_name
          CB_TF.debug("saving timber list as: #{tl_file_name}")
          CB_TF.debug("Using tally by tag") if tally_by_tag
        else
          return
        end
      end

      min_extra_timber_length = Sketchup.read_default("TF", "min_extra_timber_length", "24").to_i
      s = Sketchup.read_default("TF", "metric", 0).to_i
      if s == 1
        then metric = true
        else metric = false
      end
      s = Sketchup.read_default("TF", "roundup", 0).to_i
      if s == 1
        then roundup = true
        else roundup = false
      end

      company_name = Sketchup.read_default("TF", "company_name", "Company Name")
      project = model.title
        tm = Time.now
      ts = tm.strftime("Created on: %m/%d/%Y")

      # write the title block
      case file_format
      when "C", "T"
        tl_file = File.new(tl_file_name, "w")
        tl_file << "Timber Materials List - " + company_name + "\n"
        tl_file << "Project: " + project + "\n"
        tl_file << ts << "\n"
        row = 4
      end

      cl, ul, nl = collect_timber_lists(min_extra_timber_length, metric, roundup)
      
      if tally_by_tag
        layer_lists = {}
        model.active_entities.grep(Sketchup::ComponentInstance) do |timber|
          next if timber.hidden?
          next unless timber.layer.visible?
          ll = timber.layer
          unless layer_lists.has_key? ll
            layer_lists[ll]=TimberList.new
          end
          layer_lists[ll].add(timber, min_extra_timber_length, metric, roundup)
          # print("Added timber to tag #{ll.name}\n");
        end
  
        CB_TF.debug("condensing")
        layer_lists.each_value do |list|
          list.condense!
        end
      end  

      CB_TF.debug("exporting")
      case file_format
      when "C"  # csv mode
        tl_file << "\nTimbers:\n"
        row+=2
        if metric
          then tl_file << "Name,,W,D,L(m),L(cm)\n"
          else tl_file << "Name,,W,D,L(ft),L(in),BF\n"
        end
        row+=1
        nl.each do |ct|
          if (ct.count > 1)
            CB_TF.debug("warning: duplicate named timber:#{ct.name}")
            UI.messagebox("Warning: Duplicate Named Timber: " + ct.name + "\nDimensions will not be correct in list.")
          end
          ct.count.times do
            if metric
              tl_file << ct.name  << ",," << ct.w << "," << ct.d << "," << (ct.ft/1000.0).round(3) << "," << (ct.l/10.0).round(1) << "\n"
            else
              #                        A B      C               D               E                F
              tl_file << ct.name  << ",," << ct.w << "," << ct.d << "," << ct.ft << "," << ct.l << "," << "=(C#{row}*D#{row}*E#{row})/12" << "\n"
            end
            row+=1
          end
        end
        #            A B C D E F
        tl_file << ",,,,,,=SUM(G#{row-nl.length}:G#{row-1})\n"
        row+=1
        tl_file << "\n" << " Scantlings:\n"
        row+=2

        if metric
          then tl_file << "Name,Qty,W,D,L(m),L(cm)\n"
          else tl_file << "Name,Qty,W,D,L(ft),L(in),BF\n"
        end
        row+=1
        ul.each do |ct|
          if metric
            tl_file << ct.name << "," << ct.count << "," << ct.w << "," << ct.d << "," << (ct.ft/1000.0).round(3) << "," << (ct.l/10.0).round(1) << "\n"
          else
            tl_file << ct.name << "," << ct.count << "," << ct.w << "," << ct.d << "," << ct.ft << "," << ct.l << "," << "=(B#{row}*C#{row}*D#{row}*E#{row})/12" << "\n"
          end
          row+=1
        end
        tl_file << ",,,,,,=SUM(G#{row-ul.length}:G#{row-1})\n"
        row+=1
        tl_file << "\n" << "Tally:\n"
        row+=2

        if metric
          then tl_file << "Qty,W,D,L(m)\n"
          else tl_file << "Qty,W,D,L(ft),BF\n"
        end
        row+=1
        cl.each do |ct|
          if metric
            tl_file << ct.count << "," << ct.w << "," << ct.d << "," << (ct.ft/1000.0).round(3) << "\n"
          else
            tl_file << ct.count << "," << ct.w << "," << ct.d << "," << ct.ft << "," << "=(A#{row}*B#{row}*C#{row}*D#{row})/12" << "\n"
          end
          row+=1
        end
        tl_file << ",,,,=SUM(E#{row-cl.length}:E#{row-1})\n"
        row+=1
        if tally_by_tag
          tl_file << "\n" << "Tally by Tag:\n"
          row+=1
          if metric
            then tl_file << "Qty,W,D,L(m),V(m3)\n"
            else tl_file << "Qty,W,D,L(ft),BF\n"
          end
          row+=1
          layer_lists.each_pair do |layer, list|
            tl_file << "\n" << "<Tag: #{layer.name}>\n"
            list.each do |ct|
              if metric
                tl_file << ct.count << "," << ct.w << "," << ct.d << "," << (ct.ft/1000.0).round(3) << "," << ((ct.w * ct.d * ct.ft * ct.count)/1000000000.0).round(6) << "\n"
              else
                bf = (ct.count * ct.w * ct.d * ct.ft)/12.0
                bf = ((bf*10).round)/10.0
                tl_file << ct.count << "," << ct.w << "," << ct.d << "," << ct.ft << "," << bf.to_s << "\n"
              end
              row+=1
            end
          end
        end
        tl_file.close

      when "T" # Text file
        tl_file << "Timbers:\n"
        row+=1
        if metric
          then tl_file << "Name\t\tW\tD\tL(m)\tL(cm)\n"
          else tl_file << "Name\t\tW\tD\tL(ft)\tL(in)\tBF\n"
        end
        row+=1
        total_bf = 0.0
        nl.each do |ct|
          if (ct.count > 1)
            CB_TF.debug("warning: duplicate named timber:#{ct.name}")
            UI.messagebox("Warning: Duplicate Named Timber: " + ct.name + "\nDimensions will not be correct in list.")
          end
          ct.count.times do
            if metric
              tl_file << ct.name  << "\t\t" << ct.w << "\t" << ct.d << "\t" << (ct.ft/1000.0).round(3) << "\t" << (ct.l/10.0).round(1) << "\n"
            else
              bf = (ct.w * ct.d * ct.ft)/12.0
              total_bf += bf
              bf = ((bf*100).round)/100.0
              tl_file << ct.name  << "\t\t" << ct.w << "\t" << ct.d << "\t" << ct.ft << "\t" << ct.l << "\t" << bf.to_s << "\n"
            end
            row+=1
          end
        end
        total_bf = ((total_bf*100).round)/100.0
        #            A B C D E F
        tl_file << "\t\t\t\t\t\t" << total_bf.to_s << "\n"
        row+=1
        tl_file << "\n" << "Un-named components:\n"
        row+=2

        if metric
          then tl_file << "Name\tQty\tW\tD\tL(m)\tL(cm)\n"
          else tl_file << "Name\tQty\tW\tD\tL(ft)\tL(in)\tBF\n"
        end
        row+=1
        total_bf = 0.0
        ul.each do |ct|
          if metric
            tl_file << ct.name << "\t" << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << (ct.ft/1000.0).round(3) << "\t" << (ct.l/10.0).round(1) << "\n"
          else
            bf = (ct.count * ct.w * ct.d * ct.ft)/12.0
            total_bf += bf
            bf = ((bf*100).round)/100.0
            tl_file << ct.name << "\t" << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << ct.ft << "\t" << ct.l << "\t" << bf.to_s << "\n"
          end
          row+=1
        end
        total_bf = ((total_bf*100).round)/100.0
        tl_file << "\t\t\t\t\t\t" << total_bf.to_s << "\n"
        row+=1
        tl_file << "\n" << "Tally:\n"
        row+=2

        if metric
          then tl_file << "Qty\tW\tD\tL(m)\n"
          else tl_file << "Qty\tW\tD\tL(ft)\tBF\n"
        end
        row+=1
        total_bf = 0.0
        cl.each do |ct|
          if metric
            tl_file << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << (ct.ft/1000.0).round(3) << "\n"
          else
            bf = (ct.count * ct.w * ct.d * ct.ft)/12.0
            total_bf += bf
            bf = ((bf*100).round)/100.0
            tl_file << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << ct.ft << "\t" << bf.to_s << "\n"
          end
          row+=1
        end
        total_bf = ((total_bf*100).round)/100.0
        tl_file << "\t\t\t\t" << total_bf.to_s << "\n"
        row+=1
        if tally_by_tag
          tl_file << "\n" << "Tally by Tag:\n"
          row+=1
          if metric
            then tl_file << "Qty\tW\tD\tL(m)\tV(m3)\n"
            else tl_file << "Qty\tW\tD\tL(ft)\tBF\n"
          end
          row+=1
          layer_lists.each_pair do |layer, list|
            tl_file << "\n" << "  == Tag #{layer.name} ==\n"
            list.each do |ct|
              if metric
                tl_file << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << (ct.ft/1000.0).round(3) << "\t" << ((ct.w * ct.d * ct.ft * ct.count)/1000000000.0).round(6) << "\n"
              else
                bf = (ct.count * ct.w * ct.d * ct.ft)/12.0
                bf = ((bf*10).round)/10.0
                tl_file << ct.count << "\t" << ct.w << "\t" << ct.d << "\t" << ct.ft << "\t" << bf.to_s << "\n"
              end
              row+=1
            end
          end
        end

        tl_file.close
      end  # file format case
      CB_TF.debug("Timber list created.")
      model.definitions.purge_unused
    rescue SystemCallError => e
      UI.messagebox("Could not write the timber list (is it open in another program?).\nClose it and try again.\n\n" + e.message)
    rescue StandardError => e
      warn "TF Extensions: timber list: #{e.full_message(highlight: false)}"
      UI.messagebox("Error creating timber list: " + e.message)
    ensure
      tl_file.close if tl_file && !tl_file.closed?
    end
  end

  def CB_TF.count_joints
    joint_count = 0
    timber_count = 0
    peg_count = 0
    no_dod_count = 0
    dod = 0
    model = Sketchup.active_model
    model.active_entities.each do |timber|
      next if not timber.instance_of? Sketchup::ComponentInstance
      next if timber.hidden?
      next if not timber.layer.visible?
      next if timber.layer.name == COSMETIC_PEG_LAYER_NAME
      timber_count = timber_count + 1
      dod += timber.definition.get_attribute( JAD, "DoD", 0.0)
      if timber.definition.get_attribute( JAD, "DoD", 0.0) == 0.0 then
        no_dod_count += 1
      end
      timber.definition.entities.each do |tenon|
        next if not tenon.instance_of? Sketchup::ComponentInstance
        if tenon.definition.get_attribute( JAD, "tenon", false) then
          joint_count = joint_count + 1
          tenon.definition.entities.each do |peg|
            next if not peg.instance_of? Sketchup::Face
            next if not peg.get_attribute( JAD, "peg", false)
            # note that it takes two peg 'faces' to make one peg.
            peg_count = peg_count + 0.5
          end
        end
      end
    end
    dod = ((dod * 10000).round)/10000.0
    UI.messagebox(joint_count.to_s + " Joints in " + timber_count.to_s + " Timbers.\n" + peg_count.round.to_s + " Pegs.\n" + dod.to_s + " total DoD\n" + no_dod_count.to_s + " Timbers have no DoD", MB_OK, "Frame Stats")
  end
end # module CB_TF
