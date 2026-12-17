-------------------------------------------------------------------------------
-- Project  : PROJET 72 - 4-channel PWM generator with programmable dead-time
-- File     : write_decoder.vhd
--
-- Description:
--   Combinational block.
--   1) Write decoder: reg_wr + ch_sel -> one write enable per channel.
--        ch_sel = "00" -> channel 0
--        ch_sel = "01" -> channel 1
--        ch_sel = "10" -> channel 2
--        ch_sel = "11" -> channel 3
--      If reg_wr = '0', all write enables are '0'.
--   2) Global error: cfg_err = OR of the 4 channel errors.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity write_decoder is
    port (
        reg_wr  : in  std_logic;                     -- write pulse
        ch_sel  : in  std_logic_vector(1 downto 0);  -- selected channel
        ch_err  : in  std_logic_vector(3 downto 0);  -- error of each channel
        wr_en   : out std_logic_vector(3 downto 0);  -- write enable of each channel
        cfg_err : out std_logic                      -- global error
    );
end write_decoder;

architecture rtl of write_decoder is
begin

    -- One write enable per channel. Only the selected one can be '1'.
    wr_en(0) <= reg_wr when ch_sel = "00" else '0';
    wr_en(1) <= reg_wr when ch_sel = "01" else '0';
    wr_en(2) <= reg_wr when ch_sel = "10" else '0';
    wr_en(3) <= reg_wr when ch_sel = "11" else '0';

    -- Global error: '1' if at least one channel has an error.
    cfg_err <= ch_err(0) or ch_err(1) or ch_err(2) or ch_err(3);

end rtl;
