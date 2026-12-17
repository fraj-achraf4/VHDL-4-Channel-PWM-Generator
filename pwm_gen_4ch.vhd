-------------------------------------------------------------------------------
-- Project  : PROJET 72 - 4-channel PWM generator with programmable dead-time
-- File     : pwm_gen_4ch.vhd (top level)
--
-- Description:
--   Top level of the generator.
--   - One write_decoder (write enables + global error).
--   - Four independent pwm_channel_unit instances, created with
--     "for i in 0 to 3 generate".
--   All channels share the same configuration bus
--   (period_in, duty_in, dead_in). Only the channel selected by
--   ch_sel receives the write enable.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity pwm_gen_4ch is
    port (
        clk         : in  std_logic;
        rst_n       : in  std_logic;
        pwm_en      : in  std_logic;
        ch_sel      : in  std_logic_vector(1 downto 0);
        period_in   : in  std_logic_vector(15 downto 0);
        duty_in     : in  std_logic_vector(15 downto 0);
        dead_in     : in  std_logic_vector(7 downto 0);
        reg_wr      : in  std_logic;
        ch_en_mask  : in  std_logic_vector(3 downto 0);
        pwm_out     : out std_logic_vector(3 downto 0);
        pwm_n_out   : out std_logic_vector(3 downto 0);
        update_ack  : out std_logic_vector(3 downto 0);
        cfg_err     : out std_logic
    );
end pwm_gen_4ch;

architecture structural of pwm_gen_4ch is

    -- Component declarations (VHDL-93 style)
    component write_decoder is
        port (
            reg_wr  : in  std_logic;
            ch_sel  : in  std_logic_vector(1 downto 0);
            ch_err  : in  std_logic_vector(3 downto 0);
            wr_en   : out std_logic_vector(3 downto 0);
            cfg_err : out std_logic
        );
    end component;

    component pwm_channel_unit is
        port (
            clk        : in  std_logic;
            rst_n      : in  std_logic;
            glob_en    : in  std_logic;
            ch_en      : in  std_logic;
            wr_en      : in  std_logic;
            period_in  : in  std_logic_vector(15 downto 0);
            duty_in    : in  std_logic_vector(15 downto 0);
            dead_in    : in  std_logic_vector(7 downto 0);
            pwm_out    : out std_logic;
            pwm_n_out  : out std_logic;
            update_ack : out std_logic;
            ch_err     : out std_logic
        );
    end component;

    -- Internal signals
    signal wr_en  : std_logic_vector(3 downto 0);  -- write enable of each channel
    signal ch_err : std_logic_vector(3 downto 0);  -- error of each channel

begin

    ---------------------------------------------------------------------------
    -- Write decoder and global error
    ---------------------------------------------------------------------------
    u_decoder : write_decoder
        port map (
            reg_wr  => reg_wr,
            ch_sel  => ch_sel,
            ch_err  => ch_err,
            wr_en   => wr_en,
            cfg_err => cfg_err
        );

    ---------------------------------------------------------------------------
    -- Four independent PWM channels
    ---------------------------------------------------------------------------
    gen_channels : for i in 0 to 3 generate
        u_channel : pwm_channel_unit
            port map (
                clk        => clk,
                rst_n      => rst_n,
                glob_en    => pwm_en,
                ch_en      => ch_en_mask(i),
                wr_en      => wr_en(i),
                period_in  => period_in,
                duty_in    => duty_in,
                dead_in    => dead_in,
                pwm_out    => pwm_out(i),
                pwm_n_out  => pwm_n_out(i),
                update_ack => update_ack(i),
                ch_err     => ch_err(i)
            );
    end generate;

end structural;
