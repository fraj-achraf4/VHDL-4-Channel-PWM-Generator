\# VHDL 4-Channel PWM Generator



\## Project Overview



This project implements and simulates a configurable four-channel Pulse Width Modulation (PWM) generator using VHDL and ModelSim.



The design uses a modular hardware architecture and includes testbenches for functional verification.



\## Project Structure



| File | Description |

|---|---|

| `pwm\_channel\_unit.vhd` | Individual PWM channel |

| `pwm\_gen\_4ch.vhd` | Four-channel PWM generator |

| `write\_decoder.vhd` | Write command decoding |

| `tb\_pwm\_channel\_unit.vhd` | Individual channel testbench |

| `tb\_pwm\_gen\_4ch.vhd` | Complete PWM generator testbench |

| `PROJET\_72.mpf` | ModelSim project configuration |



\## Technologies



\- VHDL

\- ModelSim

\- Digital logic design

\- RTL design

\- Structural architecture

\- PWM generation

\- Testbench development

\- Functional verification



\## Simulation



Create the simulation library and compile the VHDL files (in this order, since the top-level design depends on the channel unit and write decoder):



```bash

vlib work

vcom -93 pwm\_channel\_unit.vhd

vcom -93 write\_decoder.vhd

vcom -93 pwm\_gen\_4ch.vhd

vcom -93 tb\_pwm\_channel\_unit.vhd

vcom -93 tb\_pwm\_gen\_4ch.vhd

```



Simulate the four-channel PWM generator:



```bash

vsim work.tb\_pwm\_gen\_4ch

add wave -r /\*

run -all

```



To simulate the single-channel testbench instead:



```bash

vsim work.tb\_pwm\_channel\_unit

add wave -r /\*

run -all

```



\## Author



Achraf Fraj

