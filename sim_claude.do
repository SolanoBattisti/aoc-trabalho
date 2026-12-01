if {[file isdirectory work]} {vdel -all -lib work}
vlib work
vmap work work

vlog -work work L1_cache.sv
vlog -work work L2_cache.sv
vlog -work work MP.sv

vlog -work work tb_claude.sv

vsim -voptargs=+acc -wlfdeleteonquit work.tb_hierarchy

quietly set StdArithNoWarnings 1
quietly set StdVitalGlitchNoWarnings 1

add wave *
run 10000ms