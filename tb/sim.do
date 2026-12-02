if {[file isdirectory work]} {vdel -all -lib work}
vlib work
vmap work work

vlog -work work ../rtl/L1_cache.sv
vlog -work work ../rtl/L2_cache.sv
vlog -work work ../rtl/MP.sv

vlog -work work PTB.sv
vlog -work work tb.sv
vlog -work work tb_top.sv

vsim -voptargs=+acc -wlfdeleteonquit work.tb_top

quietly set StdArithNoWarnings 1
quietly set StdVitalGlitchNoWarnings 1

add wave *
run 10000ms