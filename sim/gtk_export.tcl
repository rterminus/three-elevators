# Called by exportar_capturas.py in a temporary directory.
set tb top.tb_building_controller
set dut $tb.dut
set e0 "$dut.gen_elevators\[0\].u_elev"
set e1 "$dut.gen_elevators\[1\].u_elev"
set e2 "$dut.gen_elevators\[2\].u_elev"
set hall [list $tb.ext_call_valid $tb.ext_call_floor $tb.ext_call_dir]
set signals [list $tb.clk $tb.reset $tb.start]

switch -- $env(ELEVATOR_SCENARIO) {
  2 {
    lappend signals $e0.local_req_valid $e0.local_req_floor $e0.s_has_req_above \
      $e0.s_cmd_inc_floor $e0.current_floor $e0.fsm_state $e0.service_done
  }
  6 {
    lappend signals {*}$hall $e1.ext_assign_valid $e1.ext_assign_floor \
      $e1.current_floor $e1.fsm_state $e1.service_done $tb.done
  }
  8 {
    lappend signals {*}$hall \
      $e0.ext_assign_valid $e1.ext_assign_valid $e2.ext_assign_valid \
      $e0.current_floor $e1.current_floor $e2.current_floor \
      $e0.service_done $e1.service_done $e2.service_done $tb.done
  }
  10 {
    lappend signals {*}$hall "$dut.s_pending_down\[32:0\]" $tb.invalid_error
  }
  12 {
    lappend signals {*}$hall $e0.ext_assign_valid $e0.ext_assign_floor \
      $e0.fsm_state $e0.service_done $tb.done
  }
}

set status [open captura.log w]
if {[catch {
  set count [gtkwave::addSignalsFromList $signals]
  puts $status "Sinais selecionados: $count / [llength $signals]"
  if {$count != [llength $signals]} { error "Nem todos os sinais foram encontrados: $signals" }
  # GHDL stores time in femtoseconds in the GHW files.
  gtkwave::setZoomRangeTimes $env(ELEVATOR_FROM_FS) $env(ELEVATOR_TO_FS)
  gtkwave::/File/Print_To_File PS {A4 (11.68" x 8.26")} Minimal captura.ps
} err]} {
  puts $status "ERRO: $err"
}
close $status
gtkwave::/File/Quit
