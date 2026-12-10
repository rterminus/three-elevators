library ieee;
use ieee.std_logic_1164.all;
use work.elevator_pkg.all;

entity tb_elevator_datapath is
end entity tb_elevator_datapath;

architecture sim of tb_elevator_datapath is
    constant CLK_PERIOD : time := 10 ns;

    signal clk               : std_logic := '0';
    signal reset             : std_logic := '0';
    signal local_req_floor   : floor_raw_t := MIN_FLOOR;
    signal local_req_valid   : std_logic := '0';
    signal ext_assign_floor  : floor_valid_t := MIN_FLOOR;
    signal ext_assign_dir    : direction_t := DIR_IDLE;
    signal ext_assign_valid  : std_logic := '0';
    signal out_of_service    : std_logic := '0';
    signal cmd_inc_floor     : std_logic := '0';
    signal cmd_dec_floor     : std_logic := '0';
    signal cmd_set_dir       : direction_t := DIR_IDLE;
    signal cmd_load_dir      : std_logic := '0';
    signal cmd_clear_floor   : std_logic := '0';
    signal cmd_door_cnt_rst  : std_logic := '0';
    signal cmd_door_cnt_en   : std_logic := '0';
    signal current_floor     : floor_valid_t;
    signal current_dir       : direction_t;
    signal has_req_here      : std_logic;
    signal has_req_above     : std_logic;
    signal has_req_below     : std_logic;
    signal door_timer_done   : std_logic;
    signal invalid_floor_err : std_logic;
begin
    clk <= not clk after CLK_PERIOD / 2;

    dut : entity work.elevator_datapath
        port map (
            clk               => clk,
            reset             => reset,
            out_of_service    => out_of_service,
            local_req_floor   => local_req_floor,
            local_req_valid   => local_req_valid,
            ext_assign_floor  => ext_assign_floor,
            ext_assign_dir    => ext_assign_dir,
            ext_assign_valid  => ext_assign_valid,
            cmd_inc_floor     => cmd_inc_floor,
            cmd_dec_floor     => cmd_dec_floor,
            cmd_set_dir       => cmd_set_dir,
            cmd_load_dir      => cmd_load_dir,
            cmd_clear_floor   => cmd_clear_floor,
            cmd_door_cnt_rst  => cmd_door_cnt_rst,
            cmd_door_cnt_en   => cmd_door_cnt_en,
            current_floor     => current_floor,
            current_dir       => current_dir,
            has_req_here      => has_req_here,
            has_req_above     => has_req_above,
            has_req_below     => has_req_below,
            door_timer_done   => door_timer_done,
            invalid_floor_err => invalid_floor_err
        );

    p_test : process
        -- Dirige todas as entradas a cada ciclo. Os valores padrão desativam
        -- os comandos e permitem combinar estímulos com argumentos nomeados.
        procedure tick (
            rst : std_logic := '0';
            inc : std_logic := '0';
            dec : std_logic := '0';
            dir : direction_t := DIR_IDLE;
            load_dir : std_logic := '0';
            clear : std_logic := '0';
            timer_rst : std_logic := '0';
            timer_en : std_logic := '0';
            local_floor : floor_raw_t := MIN_FLOOR;
            local_valid : std_logic := '0';
            ext_floor : floor_valid_t := MIN_FLOOR;
            ext_dir : direction_t := DIR_IDLE;
            ext_valid : std_logic := '0';
            maintenance : std_logic := '0'
        ) is
        begin
            wait until falling_edge(clk);
            reset            <= rst;
            out_of_service   <= maintenance;
            cmd_inc_floor    <= inc;
            cmd_dec_floor    <= dec;
            cmd_set_dir      <= dir;
            cmd_load_dir     <= load_dir;
            cmd_clear_floor  <= clear;
            cmd_door_cnt_rst <= timer_rst;
            cmd_door_cnt_en  <= timer_en;
            local_req_floor  <= local_floor;
            local_req_valid  <= local_valid;
            ext_assign_floor <= ext_floor;
            ext_assign_dir   <= ext_dir;
            ext_assign_valid <= ext_valid;
            wait until rising_edge(clk);
            wait for 1 ns; -- Aguarda os registradores e as saídas combinacionais.
        end procedure;

        procedure check_floor (expected_floor : floor_valid_t) is
        begin
            assert current_floor = expected_floor
                report "Andar esperado " & integer'image(expected_floor) &
                       ", observado " & integer'image(current_floor)
                severity failure;
        end procedure;

        procedure check_requests (
            here_expected, above_expected, below_expected : std_logic
        ) is
        begin
            assert has_req_here = here_expected and
                   has_req_above = above_expected and
                   has_req_below = below_expected
                report "Pedidos divergentes no andar " & integer'image(current_floor) &
                       " (aqui/acima/abaixo): " & std_logic'image(has_req_here) &
                       std_logic'image(has_req_above) & std_logic'image(has_req_below) &
                       ", esperado " & std_logic'image(here_expected) &
                       std_logic'image(above_expected) & std_logic'image(below_expected)
                severity failure;
        end procedure;

        procedure check_reset is
        begin
            check_floor(MIN_FLOOR);
            assert current_dir = DIR_IDLE report "Direção após reset" severity failure;
            check_requests('0', '0', '0');
            assert door_timer_done = '0' report "Temporizador após reset" severity failure;
            assert invalid_floor_err = '0' report "Erro de andar após reset" severity failure;
        end procedure;

        procedure move_to (destination : floor_valid_t) is
            constant origin : floor_valid_t := current_floor;
        begin
            if destination > origin then
                for floor in origin + 1 to destination loop
                    tick(inc => '1');
                    check_floor(floor);
                end loop;
            elsif destination < origin then
                for floor in origin - 1 downto destination loop
                    tick(dec => '1');
                    check_floor(floor);
                end loop;
            end if;
        end procedure;
    begin
        report "Cenário 01 - Reset";
        tick(rst => '1');
        check_reset;

        report "Cenário 02 - Movimentação e retenção";
        move_to(3);
        tick;
        check_floor(3);
        move_to(1);
        tick;
        check_floor(1);

        report "Cenário 03 - Limites";
        move_to(MIN_FLOOR);
        tick(dec => '1');
        check_floor(MIN_FLOOR);
        move_to(MAX_FLOOR);
        tick(inc => '1');
        check_floor(MAX_FLOOR);

        report "Cenário 04 - Comandos conflitantes";
        move_to(MAX_FLOOR - 1);
        tick(inc => '1', dec => '1');
        check_floor(MAX_FLOOR - 1);

        report "Cenário 05 - Direção";
        tick(dir => DIR_UP, load_dir => '1');
        assert current_dir = DIR_UP report "Falha ao carregar DIR_UP" severity failure;
        tick(dir => DIR_DOWN);
        assert current_dir = DIR_UP report "Direção mudou sem carga" severity failure;
        tick(dir => DIR_DOWN, load_dir => '1');
        assert current_dir = DIR_DOWN report "Falha ao carregar DIR_DOWN" severity failure;
        tick(dir => DIR_IDLE, load_dir => '1');
        assert current_dir = DIR_IDLE report "Falha ao carregar DIR_IDLE" severity failure;

        report "Cenário 06 - Pedidos locais consecutivos";
        tick(rst => '1');
        tick(local_floor => 1, local_valid => '1');
        tick(local_floor => 3, local_valid => '1');
        move_to(1);
        check_requests('1', '1', '0');
        move_to(3);
        check_requests('1', '0', '1');

        -- As saídas agregam os três vetores. Pedidos isolados permitem
        -- verificar a aceitação de cada entrada externa pelas portas públicas.
        report "Cenário 07 - Pedidos externos e locais simultâneos";
        tick(rst => '1');
        tick(ext_floor => 1, ext_dir => DIR_UP, ext_valid => '1',
             local_floor => 2, local_valid => '1');
        tick(ext_floor => 3, ext_dir => DIR_DOWN, ext_valid => '1');
        move_to(1);
        check_requests('1', '1', '0');
        move_to(2);
        check_requests('1', '1', '1');
        move_to(3);
        check_requests('1', '0', '1');

        report "Cenário 08 - Comparadores em posições distintas";
        tick(rst => '1');
        tick(local_floor => MIN_FLOOR, local_valid => '1');
        tick(local_floor => MAX_FLOOR, local_valid => '1');
        check_requests('1', '1', '0');
        move_to(1);
        check_requests('0', '1', '1');
        move_to(MAX_FLOOR);
        check_requests('1', '0', '1');

        report "Cenário 09 - Limpeza de pedidos coincidentes";
        tick(rst => '1');
        move_to(2);
        tick(local_floor => 2, local_valid => '1',
             ext_floor => 2, ext_dir => DIR_UP, ext_valid => '1');
        tick(local_floor => 1, local_valid => '1',
             ext_floor => 2, ext_dir => DIR_DOWN, ext_valid => '1');
        tick(ext_floor => 3, ext_dir => DIR_DOWN, ext_valid => '1');
        check_requests('1', '1', '1');
        tick(clear => '1');
        check_requests('0', '1', '1');
        move_to(1);
        check_requests('1', '1', '0');
        move_to(3);
        check_requests('1', '0', '1');

        report "Cenário 10 - Inclusão vence limpeza na mesma borda";
        tick(rst => '1');
        move_to(1);
        tick(local_floor => 1, local_valid => '1');
        tick(clear => '1', local_floor => 1, local_valid => '1');
        check_requests('1', '0', '0');
        tick(clear => '1');
        check_requests('0', '0', '0');
        for dir in DIR_UP to DIR_DOWN loop
            tick(ext_floor => 1, ext_dir => dir, ext_valid => '1');
            tick(clear => '1', ext_floor => 1, ext_dir => dir, ext_valid => '1');
            check_requests('1', '0', '0');
            tick(clear => '1');
            check_requests('0', '0', '0');
        end loop;

        report "Cenário 11 - Todos os códigos de andar inválidos";
        tick(rst => '1');
        tick(local_floor => MAX_FLOOR, local_valid => '1');
        move_to(MAX_FLOOR);
        for code in MAX_FLOOR + 1 to floor_raw_t'high loop
            tick(local_floor => code, local_valid => '1');
            assert invalid_floor_err = '1'
                report "Faltou erro para o código " & integer'image(code)
                severity failure;
            check_requests('1', '0', '0');
            tick(local_floor => code);
            assert invalid_floor_err = '0'
                report "Erro com local_req_valid desativado, código " & integer'image(code)
                severity failure;
            check_requests('1', '0', '0');
        end loop;
        tick(clear => '1');
        check_requests('0', '0', '0');

        report "Cenário 12 - Chamadas externas inválidas";
        tick(rst => '1');
        tick(ext_floor => 1, ext_dir => DIR_IDLE, ext_valid => '1');
        check_requests('0', '0', '0');
        tick(ext_floor => MAX_FLOOR, ext_dir => DIR_UP, ext_valid => '1');
        check_requests('0', '0', '0');
        tick(ext_floor => MIN_FLOOR, ext_dir => DIR_DOWN, ext_valid => '1');
        check_requests('0', '0', '0');

        report "Cenário 13 - Temporizador";
        tick(rst => '1');
        for count in 1 to DOOR_OPEN_TIME loop
            tick(timer_en => '1');
            if count < DOOR_OPEN_TIME then
                assert door_timer_done = '0' report "Temporizador antecipado" severity failure;
                for pause in 1 to DOOR_OPEN_TIME loop
                    tick;
                    assert door_timer_done = '0'
                        report "Temporizador avançou sem habilitação" severity failure;
                end loop;
            else
                assert door_timer_done = '1' report "Temporizador atrasado" severity failure;
            end if;
        end loop;

        -- A porta pública permite observar a manutenção de done além do
        -- limite. O valor interno do contador não é diretamente observável.
        for extra in 1 to DOOR_OPEN_TIME + 1 loop
            tick(timer_en => '1');
            assert door_timer_done = '1' report "Fim de tempo não foi mantido" severity failure;
        end loop;
        tick;
        assert door_timer_done = '1' report "Fim de tempo não reteve sem habilitação"
            severity failure;
        tick(timer_rst => '1', timer_en => '1');
        assert door_timer_done = '0' report "Reset do contador não prevaleceu" severity failure;
        for count in 1 to DOOR_OPEN_TIME - 1 loop
            tick(timer_en => '1');
            assert door_timer_done = '0'
                report "Contador começou acima de zero após reset concorrente"
                severity failure;
        end loop;
        tick(timer_en => '1');
        assert door_timer_done = '1' report "Contador não reiniciou a contagem"
            severity failure;

        report "Cenário 14 - Reset durante operação com comandos ativos";
        tick(rst => '1');
        move_to(2);
        tick(dir => DIR_UP, load_dir => '1',
             local_floor => 2, local_valid => '1',
             ext_floor => 3, ext_dir => DIR_UP, ext_valid => '1');
        tick(ext_floor => 1, ext_dir => DIR_DOWN, ext_valid => '1');
        for count in 1 to DOOR_OPEN_TIME loop
            tick(timer_en => '1');
        end loop;
        tick(local_floor => floor_raw_t'high, local_valid => '1');
        check_floor(2);
        check_requests('1', '1', '1');
        assert current_dir = DIR_UP and door_timer_done = '1' and invalid_floor_err = '1'
            report "Precondições do reset em operação" severity failure;

        wait until falling_edge(clk);
        reset            <= '1';
        cmd_inc_floor    <= '1';
        cmd_load_dir     <= '1';
        cmd_set_dir      <= DIR_DOWN;
        cmd_clear_floor  <= '1';
        cmd_door_cnt_en  <= '1';
        ext_assign_floor <= 4;
        ext_assign_dir   <= DIR_UP;
        ext_assign_valid <= '1';
        -- O pedido local inválido também permanece habilitado durante o reset.
        wait for 1 ns;
        check_floor(2);
        check_requests('1', '1', '1');
        assert current_dir = DIR_UP and door_timer_done = '1' and invalid_floor_err = '1'
            report "Reset afetou os registradores antes da borda de subida" severity failure;
        wait until rising_edge(clk);
        wait for 1 ns;
        check_reset;
        tick;
        check_reset;
        for count in 1 to DOOR_OPEN_TIME - 1 loop
            tick(timer_en => '1');
            assert door_timer_done = '0'
                report "Reset global deixou o contador acima de zero" severity failure;
        end loop;
        tick(timer_en => '1');
        assert door_timer_done = '1' report "Temporizador não completou após reset global"
            severity failure;

        report "Regressão adicional - manutenção preserva pedidos locais";
        tick(rst => '1');
        move_to(1);
        tick(local_floor => 1, local_valid => '1',
             ext_floor => 2, ext_dir => DIR_UP, ext_valid => '1');
        tick(ext_floor => 3, ext_dir => DIR_DOWN, ext_valid => '1');
        check_requests('1', '1', '0');
        tick(maintenance => '1', clear => '1', local_floor => 0, local_valid => '1',
             ext_floor => 4, ext_dir => DIR_UP, ext_valid => '1');
        check_requests('1', '0', '1');
        tick;
        check_requests('1', '0', '1');
        tick(ext_floor => 4, ext_dir => DIR_UP, ext_valid => '1');
        check_requests('1', '1', '1');

        report "Sucesso: os 14 cenários do tb_elevator_datapath passaram.";
        std.env.finish;
        wait;
    end process;
end architecture sim;
