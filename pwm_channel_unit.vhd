-------------------------------------------------------------------------------
-- Project  : PROJET 72 - 4-channel PWM generator with programmable dead-time
-- File     : pwm_channel_unit.vhd
-- Level    : Licence 3 EEA - VHDL module
--
-- Description:
--   One PWM channel. It contains:
--     - a free 16-bit counter (0 .. period-1),
--     - shadow registers (written by the user),
--     - active registers (used by the comparators),
--     - the update logic (double buffering with a pending flag),
--     - the window comparators for pwm_out and pwm_n_out,
--     - the error detection (duty > period or 2*dead >= period).
--
--   No state machine is used. Only counters, registers,
--   comparators and combinational logic.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity pwm_channel_unit is
    port (
        clk        : in  std_logic;                      -- system clock (rising edge)
        rst_n      : in  std_logic;                      -- asynchronous reset, active low
        glob_en    : in  std_logic;                      -- global enable (pwm_en)
        ch_en      : in  std_logic;                      -- channel enable (one bit of ch_en_mask)
        wr_en      : in  std_logic;                      -- write enable from the write decoder
        period_in  : in  std_logic_vector(15 downto 0);  -- new period value (ticks)
        duty_in    : in  std_logic_vector(15 downto 0);  -- new duty value (ticks)
        dead_in    : in  std_logic_vector(7 downto 0);   -- new dead-time value (ticks)
        pwm_out    : out std_logic;                      -- main PWM output
        pwm_n_out  : out std_logic;                      -- complementary PWM output
        update_ack : out std_logic;                      -- 1-cycle pulse: new config is active
        ch_err     : out std_logic                       -- configuration error of this channel
    );
end pwm_channel_unit;

architecture rtl of pwm_channel_unit is

    -- 16-bit counter of the channel
    signal cnt          : unsigned(15 downto 0);

    -- Shadow registers (written by reg_wr)
    signal shadow_period : unsigned(15 downto 0);
    signal shadow_duty   : unsigned(15 downto 0);
    signal shadow_dead   : unsigned(7 downto 0);

    -- Active registers (used by the comparators)
    signal active_period : unsigned(15 downto 0);
    signal active_duty   : unsigned(15 downto 0);
    signal active_dead   : unsigned(7 downto 0);

    -- '1' when the shadow registers hold a value not yet applied
    signal pending       : std_logic;

    -- Internal copy of update_ack (VHDL-93 cannot read an output port)
    signal ack_reg       : std_logic;

    -- '1' when the channel is allowed to run
    signal en            : std_logic;

    -- '1' on the last tick of the period (cnt = period - 1)
    signal end_of_period : std_logic;

    -- 17-bit copies of the values. One more bit avoids overflow
    -- when we compute duty + dead and 2 * dead.
    signal cnt_ext        : unsigned(16 downto 0);
    signal period_ext     : unsigned(16 downto 0);
    signal duty_ext       : unsigned(16 downto 0);
    signal dead_ext       : unsigned(16 downto 0);
    signal duty_plus_dead : unsigned(16 downto 0);
    signal dead_x2        : unsigned(16 downto 0);

    -- Comparator results
    signal main_window   : std_logic;   -- dead <= cnt < duty
    signal comp_window   : std_logic;   -- duty + dead <= cnt < period
    signal cfg_bad       : std_logic;   -- active configuration is invalid

begin

    ---------------------------------------------------------------------------
    -- Enable: the channel runs only if the global enable AND
    -- the channel enable are both '1'.
    ---------------------------------------------------------------------------
    en <= glob_en and ch_en;

    ---------------------------------------------------------------------------
    -- Extended values (17 bits) for safe arithmetic
    ---------------------------------------------------------------------------
    cnt_ext        <= resize(cnt, 17);
    period_ext     <= resize(active_period, 17);
    duty_ext       <= resize(active_duty, 17);
    dead_ext       <= resize(active_dead, 17);
    duty_plus_dead <= duty_ext + dead_ext;          -- max 65535 + 255, fits in 17 bits
    dead_x2        <= dead_ext(15 downto 0) & '0';  -- 2 * dead (shift left by one bit)

    ---------------------------------------------------------------------------
    -- End of period: cnt + 1 >= period.
    -- Normal case: this is true when cnt = period - 1.
    -- If period = 0, it is always true, so the counter stays at 0
    -- (and the error flag is set, see below).
    ---------------------------------------------------------------------------
    end_of_period <= '1' when (cnt_ext + 1) >= period_ext else '0';

    ---------------------------------------------------------------------------
    -- Counter process
    -- Counts 0, 1, ..., period-1, 0, 1, ...
    -- When the channel is disabled, the counter is cleared to 0,
    -- so a new period always starts from 0 when it is enabled again.
    ---------------------------------------------------------------------------
    counter_proc : process (clk, rst_n)
    begin
        if rst_n = '0' then
            cnt <= (others => '0');
        elsif rising_edge(clk) then
            if en = '1' then
                if end_of_period = '1' then
                    cnt <= (others => '0');      -- go back to 0
                else
                    cnt <= cnt + 1;              -- count up
                end if;
            else
                cnt <= (others => '0');          -- channel stopped
            end if;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Configuration registers (double buffering)
    --
    -- 1) A write (wr_en = '1') loads the shadow registers and sets
    --    the pending flag.
    -- 2) If a value is pending, it is copied to the active registers:
    --      - at the end of the period (cnt = period - 1), or
    --      - at once if the channel is disabled.
    --    At the same time update_ack is '1' for one clock cycle.
    -- 3) If a write and a transfer happen on the same clock edge,
    --    the transfer uses the OLD shadow value, and the NEW value
    --    stays pending for the next period (the write has priority
    --    on the pending flag).
    ---------------------------------------------------------------------------
    config_proc : process (clk, rst_n)
    begin
        if rst_n = '0' then
            shadow_period <= (others => '0');
            shadow_duty   <= (others => '0');
            shadow_dead   <= (others => '0');
            active_period <= (others => '0');
            active_duty   <= (others => '0');
            active_dead   <= (others => '0');
            pending       <= '0';
            ack_reg       <= '0';
        elsif rising_edge(clk) then
            -- default: no acknowledge
            ack_reg <= '0';

            -- transfer shadow -> active
            if pending = '1' and (en = '0' or end_of_period = '1') then
                active_period <= shadow_period;
                active_duty   <= shadow_duty;
                active_dead   <= shadow_dead;
                pending       <= '0';
                ack_reg       <= '1';
            end if;

            -- new write -> shadow registers
            if wr_en = '1' then
                shadow_period <= unsigned(period_in);
                shadow_duty   <= unsigned(duty_in);
                shadow_dead   <= unsigned(dead_in);
                pending       <= '1';
            end if;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Error detection (combinational)
    -- Error if duty > period OR 2 * dead >= period.
    -- Note: period = 0 gives 2 * dead >= 0, so it is always an error.
    ---------------------------------------------------------------------------
    cfg_bad <= '1' when (duty_ext > period_ext) or (dead_x2 >= period_ext) else '0';

    ---------------------------------------------------------------------------
    -- Window comparators (equations of the project document)
    --   pwm_out   = 1 when  dead        <= cnt < duty
    --   pwm_n_out = 1 when  duty + dead <= cnt < period
    -- If duty <= dead, the first window is empty: pwm_out stays at 0.
    ---------------------------------------------------------------------------
    main_window <= '1' when (cnt_ext >= dead_ext) and (cnt_ext < duty_ext) else '0';
    comp_window <= '1' when (cnt_ext >= duty_plus_dead) and (cnt_ext < period_ext) else '0';

    ---------------------------------------------------------------------------
    -- Outputs
    -- The outputs are '1' only if the channel is enabled AND
    -- the configuration is valid. An error forces both outputs to '0'
    -- immediately (combinational path).
    ---------------------------------------------------------------------------
    pwm_out    <= main_window and en and (not cfg_bad);
    pwm_n_out  <= comp_window and en and (not cfg_bad);
    ch_err     <= en and cfg_bad;          -- error only on an enabled channel
    update_ack <= ack_reg;

end rtl;
