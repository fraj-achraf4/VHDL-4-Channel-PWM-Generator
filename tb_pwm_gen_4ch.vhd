-------------------------------------------------------------------------------
-- Project  : PROJET 72 - 4-channel PWM generator with programmable dead-time
-- File     : tb_pwm_gen_4ch.vhd
--
-- Self-checking testbench for the top level (pwm_gen_4ch).
--   Test 1  : reset
--   Test 2  : channel 0 with period = 100, duty = 40, dead = 5
--   Test 7  : four independent channels + write decoder
--   Test 8  : global enable (pwm_en) and channel mask (ch_en_mask)
--   Test 9  : global error aggregation (cfg_err)
--   Test 10 : pwm_out(i) and pwm_n_out(i) never '1' at the same time
--
-- Simulation clock: 10 ns (simulation assumption).
--
-- How the checks work:
--   - stim_proc drives the inputs (on falling edges of the clock).
--   - check_proc is a simple reference model. It runs during the whole
--     simulation and compares, on every falling edge, the outputs of the
--     four channels with the expected values:
--       * at each rising edge it updates its own copy of each counter,
--       * at each falling edge it computes the expected outputs with the
--         equations of the document and compares them.
--     When update_ack(i) = '1', the model copies the values written by
--     stim_proc for channel i (exp_period, exp_duty, exp_dead) into its
--     own "active" values.
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_pwm_gen_4ch is
end tb_pwm_gen_4ch;

architecture sim of tb_pwm_gen_4ch is

    component pwm_gen_4ch is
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
    end component;

    constant CLK_PERIOD : time := 10 ns;

    -- simple array type: one integer per channel
    type int_array is array (0 to 3) of integer;

    signal clk        : std_logic := '0';
    signal rst_n      : std_logic := '0';
    signal pwm_en     : std_logic := '0';
    signal ch_sel     : std_logic_vector(1 downto 0)  := "00";
    signal period_in  : std_logic_vector(15 downto 0) := (others => '0');
    signal duty_in    : std_logic_vector(15 downto 0) := (others => '0');
    signal dead_in    : std_logic_vector(7 downto 0)  := (others => '0');
    signal reg_wr     : std_logic := '0';
    signal ch_en_mask : std_logic_vector(3 downto 0)  := "0000";
    signal pwm_out    : std_logic_vector(3 downto 0);
    signal pwm_n_out  : std_logic_vector(3 downto 0);
    signal update_ack : std_logic_vector(3 downto 0);
    signal cfg_err    : std_logic;

    -- Last values written to each channel (used by the reference model)
    signal exp_period : int_array := (0, 0, 0, 0);
    signal exp_duty   : int_array := (0, 0, 0, 0);
    signal exp_dead   : int_array := (0, 0, 0, 0);

    signal sim_done     : std_logic := '0';
    signal check_errors : integer   := 0;   -- errors found by check_proc
    signal nb_checks    : integer   := 0;   -- number of comparisons done

begin

    ---------------------------------------------------------------------------
    -- Device under test
    ---------------------------------------------------------------------------
    dut : pwm_gen_4ch
        port map (
            clk        => clk,
            rst_n      => rst_n,
            pwm_en     => pwm_en,
            ch_sel     => ch_sel,
            period_in  => period_in,
            duty_in    => duty_in,
            dead_in    => dead_in,
            reg_wr     => reg_wr,
            ch_en_mask => ch_en_mask,
            pwm_out    => pwm_out,
            pwm_n_out  => pwm_n_out,
            update_ack => update_ack,
            cfg_err    => cfg_err
        );

    ---------------------------------------------------------------------------
    -- Clock: 10 ns. It stops when sim_done = '1'.
    ---------------------------------------------------------------------------
    clk_proc : process
    begin
        while sim_done = '0' loop
            clk <= '0';
            wait for CLK_PERIOD / 2;
            clk <= '1';
            wait for CLK_PERIOD / 2;
        end loop;
        wait;
    end process;

    ---------------------------------------------------------------------------
    -- Reference model and continuous checks (includes Test 10)
    ---------------------------------------------------------------------------
    check_proc : process (clk, rst_n)
        variable cnt      : int_array := (0, 0, 0, 0);  -- model of the counters
        variable act_p    : int_array := (0, 0, 0, 0);  -- model of active period
        variable act_d    : int_array := (0, 0, 0, 0);  -- model of active duty
        variable act_dt   : int_array := (0, 0, 0, 0);  -- model of active dead
        variable en       : boolean;
        variable err      : boolean;
        variable any_err  : boolean;
        variable exp_main : std_logic;
        variable exp_comp : std_logic;
        variable nerr     : integer;
    begin
        if rst_n = '0' then
            for i in 0 to 3 loop
                cnt(i)    := 0;
                act_p(i)  := 0;
                act_d(i)  := 0;
                act_dt(i) := 0;
            end loop;

        elsif rising_edge(clk) then
            -- update the model of each counter (same rule as the RTL)
            for i in 0 to 3 loop
                en := (pwm_en = '1') and (ch_en_mask(i) = '1');
                if en then
                    if cnt(i) + 1 >= act_p(i) then
                        cnt(i) := 0;
                    else
                        cnt(i) := cnt(i) + 1;
                    end if;
                else
                    cnt(i) := 0;
                end if;
            end loop;

        elsif falling_edge(clk) then
            nerr    := 0;
            any_err := false;
            for i in 0 to 3 loop
                -- a new configuration became active on channel i
                if update_ack(i) = '1' then
                    act_p(i)  := exp_period(i);
                    act_d(i)  := exp_duty(i);
                    act_dt(i) := exp_dead(i);
                end if;

                en  := (pwm_en = '1') and (ch_en_mask(i) = '1');
                err := en and ((act_d(i) > act_p(i)) or (2 * act_dt(i) >= act_p(i)));
                if err then
                    any_err := true;
                end if;

                -- expected outputs (equations of the document)
                exp_main := '0';
                exp_comp := '0';
                if en and not err then
                    if cnt(i) >= act_dt(i) and cnt(i) < act_d(i) then
                        exp_main := '1';
                    end if;
                    if cnt(i) >= act_d(i) + act_dt(i) and cnt(i) < act_p(i) then
                        exp_comp := '1';
                    end if;
                end if;

                if pwm_out(i) /= exp_main or pwm_n_out(i) /= exp_comp then
                    report "CHECK ERROR: channel " & integer'image(i)
                         & " wrong output at counter = " & integer'image(cnt(i)) severity error;
                    nerr := nerr + 1;
                end if;

                -- Test 10: never both outputs HIGH on the same channel
                if pwm_out(i) = '1' and pwm_n_out(i) = '1' then
                    report "TEST 10 ERROR: channel " & integer'image(i)
                         & " has pwm_out and pwm_n_out HIGH" severity error;
                    nerr := nerr + 1;
                end if;
            end loop;

            -- global error = OR of the channel errors
            if (any_err and cfg_err /= '1') or ((not any_err) and cfg_err /= '0') then
                report "CHECK ERROR: wrong cfg_err" severity error;
                nerr := nerr + 1;
            end if;

            check_errors <= check_errors + nerr;
            nb_checks    <= nb_checks + 1;
        end if;
    end process;

    ---------------------------------------------------------------------------
    -- Stimulus
    ---------------------------------------------------------------------------
    stim_proc : process
        constant P : int_array := (100, 200, 150, 80);   -- Test 7 periods
        constant D : int_array := (40, 100, 60, 30);     -- Test 7 duties
        constant T : int_array := (5, 10, 8, 4);         -- Test 7 dead-times
        variable errors     : integer := 0;
        variable errors_old : integer := 0;
        variable one_hot    : std_logic_vector(3 downto 0);
        variable timeout    : integer;
        variable nb_main    : integer;
        variable nb_comp    : integer;
    begin
        -----------------------------------------------------------------------
        -- TEST 1: reset
        -----------------------------------------------------------------------
        report "TEST 1: reset";
        errors_old := errors;
        rst_n <= '0';
        for k in 0 to 4 loop
            wait until falling_edge(clk);
            if pwm_out /= "0000" or pwm_n_out /= "0000" or update_ack /= "0000" or cfg_err /= '0' then
                report "TEST 1 ERROR: outputs not 0 during reset" severity error;
                errors := errors + 1;
            end if;
        end loop;
        rst_n <= '1';
        wait until falling_edge(clk);
        if errors = errors_old then
            report "TEST 1 (reset) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 7 (part 1): write the 4 channels while pwm_en = '0'.
        -- The channels are disabled, so each configuration is applied
        -- at once. We check that ONLY the selected channel gives update_ack.
        -----------------------------------------------------------------------
        report "TEST 7: configuration of the 4 channels (write decoder)";
        errors_old := errors;
        for i in 0 to 3 loop
            ch_sel     <= std_logic_vector(to_unsigned(i, 2));
            period_in  <= std_logic_vector(to_unsigned(P(i), 16));
            duty_in    <= std_logic_vector(to_unsigned(D(i), 16));
            dead_in    <= std_logic_vector(to_unsigned(T(i), 8));
            reg_wr     <= '1';
            exp_period(i) <= P(i);
            exp_duty(i)   <= D(i);
            exp_dead(i)   <= T(i);
            wait until falling_edge(clk);    -- shadow of channel i loaded
            reg_wr <= '0';
            if update_ack /= "0000" then
                report "TEST 7 ERROR: update_ack too early" severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);    -- active of channel i loaded
            one_hot    := "0000";
            one_hot(i) := '1';
            if update_ack /= one_hot then
                report "TEST 7 ERROR: wrong update_ack for channel " & integer'image(i) severity error;
                errors := errors + 1;
            end if;
        end loop;

        -----------------------------------------------------------------------
        -- TEST 7 (part 2) and TEST 2: start the 4 channels together.
        -- check_proc compares every tick. 1200 ticks = common multiple of
        -- the 4 periods (100, 200, 150, 80).
        -- We also count the HIGH ticks of channel 0 in its first period.
        -----------------------------------------------------------------------
        pwm_en     <= '1';
        ch_en_mask <= "1111";
        wait for 1 ns;
        nb_main := 0;
        nb_comp := 0;
        for k in 0 to 1199 loop
            if k < 100 then
                if pwm_out(0) = '1' then nb_main := nb_main + 1; end if;
                if pwm_n_out(0) = '1' then nb_comp := nb_comp + 1; end if;
            end if;
            wait until falling_edge(clk);
        end loop;
        report "TEST 2: channel 0, main PWM HIGH = " & integer'image(nb_main)
             & " ticks, complementary HIGH = " & integer'image(nb_comp) & " ticks";
        if nb_main /= 35 or nb_comp /= 55 then
            report "TEST 2 ERROR: wrong durations on channel 0" severity error;
            errors := errors + 1;
        end if;

        -----------------------------------------------------------------------
        -- TEST 7 (part 3): write channel 1 while all channels run.
        -- Only channel 1 must change, at the end of ITS period.
        -----------------------------------------------------------------------
        ch_sel    <= "01";
        period_in <= std_logic_vector(to_unsigned(200, 16));
        duty_in   <= std_logic_vector(to_unsigned(120, 16));
        dead_in   <= std_logic_vector(to_unsigned(10, 8));
        reg_wr    <= '1';
        exp_duty(1) <= 120;
        wait until falling_edge(clk);
        reg_wr <= '0';
        timeout := 0;
        while update_ack(1) /= '1' and timeout < 300 loop
            if update_ack /= "0000" then
                report "TEST 7 ERROR: update_ack on a channel that was not written" severity error;
                errors := errors + 1;
            end if;
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if timeout = 300 or update_ack /= "0010" then
            report "TEST 7 ERROR: write to channel 1 not applied correctly" severity error;
            errors := errors + 1;
        end if;
        for k in 0 to 599 loop
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old and check_errors = 0 then
            report "TEST 7 (four independent channels) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 8: global and individual enable
        -----------------------------------------------------------------------
        report "TEST 8: global enable and channel mask";
        errors_old := errors;
        -- a) pwm_en = '0': all outputs at 0
        pwm_en <= '0';
        for k in 0 to 49 loop
            wait until falling_edge(clk);
            if pwm_out /= "0000" or pwm_n_out /= "0000" or cfg_err /= '0' then
                report "TEST 8 ERROR: outputs not 0 with pwm_en = 0" severity error;
                errors := errors + 1;
            end if;
        end loop;
        -- b) pwm_en = '1' but channel 2 disabled by the mask
        pwm_en     <= '1';
        ch_en_mask <= "1011";
        for k in 0 to 299 loop
            wait until falling_edge(clk);
            if pwm_out(2) /= '0' or pwm_n_out(2) /= '0' then
                report "TEST 8 ERROR: channel 2 outputs not 0 when masked" severity error;
                errors := errors + 1;
            end if;
        end loop;
        -- c) new configuration for channel 2 while it is disabled:
        --    it must be applied at once (no period end needed)
        ch_sel    <= "10";
        period_in <= std_logic_vector(to_unsigned(150, 16));
        duty_in   <= std_logic_vector(to_unsigned(90, 16));
        dead_in   <= std_logic_vector(to_unsigned(8, 8));
        reg_wr    <= '1';
        exp_duty(2) <= 90;
        wait until falling_edge(clk);
        reg_wr <= '0';
        wait until falling_edge(clk);
        if update_ack /= "0100" then
            report "TEST 8 ERROR: configuration of disabled channel 2 not applied at once" severity error;
            errors := errors + 1;
        end if;
        -- d) enable channel 2 again; the others continue (check_proc)
        ch_en_mask <= "1111";
        for k in 0 to 599 loop
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old and check_errors = 0 then
            report "TEST 8 (global and individual enable) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- TEST 9: global error aggregation
        -- Channel 3 receives duty = 100 > period = 80 (invalid).
        -----------------------------------------------------------------------
        report "TEST 9: invalid configuration on channel 3";
        errors_old := errors;
        ch_sel    <= "11";
        period_in <= std_logic_vector(to_unsigned(80, 16));
        duty_in   <= std_logic_vector(to_unsigned(100, 16));
        dead_in   <= std_logic_vector(to_unsigned(4, 8));
        reg_wr    <= '1';
        exp_duty(3) <= 100;
        wait until falling_edge(clk);
        reg_wr <= '0';
        timeout := 0;
        while update_ack(3) /= '1' and timeout < 200 loop
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if timeout = 200 then
            report "TEST 9 ERROR: configuration of channel 3 never applied" severity error;
            errors := errors + 1;
        end if;
        -- during 300 ticks: cfg_err = 1, channel 3 outputs = 0,
        -- the other channels continue (checked by check_proc)
        nb_main := 0;
        for k in 0 to 299 loop
            if cfg_err /= '1' or pwm_out(3) /= '0' or pwm_n_out(3) /= '0' then
                report "TEST 9 ERROR: error not reported or channel 3 not stopped" severity error;
                errors := errors + 1;
            end if;
            if pwm_out(0) = '1' then nb_main := nb_main + 1; end if;
            wait until falling_edge(clk);
        end loop;
        if nb_main = 0 then
            report "TEST 9 ERROR: channel 0 stopped working" severity error;
            errors := errors + 1;
        end if;
        -- correct channel 3 again: cfg_err must go back to 0
        duty_in <= std_logic_vector(to_unsigned(30, 16));
        reg_wr  <= '1';
        exp_duty(3) <= 30;
        wait until falling_edge(clk);
        reg_wr <= '0';
        timeout := 0;
        while update_ack(3) /= '1' and timeout < 200 loop
            wait until falling_edge(clk);
            timeout := timeout + 1;
        end loop;
        if cfg_err /= '0' then
            report "TEST 9 ERROR: cfg_err does not go back to 0" severity error;
            errors := errors + 1;
        end if;
        for k in 0 to 199 loop
            wait until falling_edge(clk);
        end loop;
        if errors = errors_old and check_errors = 0 then
            report "TEST 9 (global error aggregation) PASSED";
        end if;

        -----------------------------------------------------------------------
        -- Final result
        -----------------------------------------------------------------------
        pwm_en <= '0';
        wait until falling_edge(clk);
        wait until falling_edge(clk);
        report "Reference model: " & integer'image(nb_checks) & " clock cycles checked, "
             & integer'image(check_errors) & " errors";
        if check_errors = 0 then
            report "TEST 10 (no simultaneous HIGH outputs, 4 channels) PASSED";
        end if;
        errors := errors + check_errors;
        if errors = 0 then
            report "==== tb_pwm_gen_4ch: ALL TESTS PASSED ====";
        else
            report "==== tb_pwm_gen_4ch: FAILED, number of errors = "
                 & integer'image(errors) & " ====" severity error;
        end if;
        sim_done <= '1';
        wait;
    end process;

end sim;
