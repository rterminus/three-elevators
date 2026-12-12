library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.elevator_pkg.all;

-- [Integrante 2] Bancada do controlador local, com PO e PC integradas.
-- Verifica os cenários 1 a 4 e a parte local do cenário 10 pelas portas do controlador.
entity tb_elevator_controller is
end entity tb_elevator_controller;

architecture sim of tb_elevator_controller is
    subtype cycles_t is natural range 0 to 100000;

    constant C_CLK_PERIOD : time     := 10 ns;
    constant C_TIMEOUT    : cycles_t := 2000; -- Limite de espera por atendimento.
    constant C_DOOR_MAX   : cycles_t := 1000; -- Limite de espera pelo fechamento da porta.
    constant C_STABLE     : cycles_t := 10;   -- Ciclos de observação para confirmar que a cabine ficou parada.

    signal clk               : std_logic     := '0';
    signal reset             : std_logic     := '0';
    signal start             : std_logic     := '0';
    signal out_of_service    : std_logic     := '0';
    signal local_req_floor   : floor_raw_t   := 0;
    signal local_req_valid   : std_logic     := '0';
    -- As entradas do escalonador ficam inativas nesta bancada de pedidos locais.
    signal ext_assign_floor  : floor_valid_t := 0;
    signal ext_assign_dir    : direction_t   := DIR_IDLE;
    signal ext_assign_valid  : std_logic     := '0';
    signal current_floor     : floor_valid_t;
    signal current_dir       : direction_t;
    signal fsm_state         : elevator_state_t;
    signal service_done      : std_logic;
    signal serviced_floor    : floor_valid_t;
    signal serviced_dir      : direction_t;
    signal invalid_floor_err : std_logic;

    signal sim_done    : boolean  := false;
    signal err_allowed : boolean  := false; -- Permite invalid_floor_err somente no cenário 10b.
    signal mon_errors  : cycles_t := 0;
begin
    clk <= not clk after C_CLK_PERIOD / 2 when not sim_done else '0';

    dut : entity work.elevator_controller
        port map (
            clk               => clk,
            reset             => reset,
            start             => start,
            out_of_service    => out_of_service,
            local_req_floor   => local_req_floor,
            local_req_valid   => local_req_valid,
            ext_assign_floor  => ext_assign_floor,
            ext_assign_dir    => ext_assign_dir,
            ext_assign_valid  => ext_assign_valid,
            current_floor     => current_floor,
            current_dir       => current_dir,
            fsm_state         => fsm_state,
            service_done      => service_done,
            serviced_floor    => serviced_floor,
            serviced_dir      => serviced_dir,
            invalid_floor_err => invalid_floor_err
        );

    -- Verificações realizadas a cada ciclo em todos os cenários.
    p_monitor : process
        variable v_prev_floor : floor_valid_t    := 0;
        variable v_prev_state : elevator_state_t := ST_IDLE;
        variable v_count      : cycles_t         := 0;

        procedure mon_check (cond : boolean; msg : string) is
        begin
            assert cond report "MONITOR: " & msg severity error;
            if not cond then
                v_count := v_count + 1;
            end if;
        end procedure;
    begin
        wait until falling_edge(clk);
        if reset = '0' then
            -- A posição varia no máximo um andar por ciclo, apenas em movimento.
            mon_check(abs (current_floor - v_prev_floor) <= 1,
                      "andar pulou de " & integer'image(v_prev_floor) & " para " &
                      integer'image(current_floor));
            if current_floor > v_prev_floor then
                mon_check(v_prev_state = ST_MOVING_UP,
                          "andar subiu em " & elevator_state_t'image(v_prev_state));
            elsif current_floor < v_prev_floor then
                mon_check(v_prev_state = ST_MOVING_DOWN,
                          "andar desceu em " & elevator_state_t'image(v_prev_state));
            end if;

            if fsm_state = ST_MOVING_UP then
                mon_check(current_dir = DIR_UP, "ST_MOVING_UP com current_dir /= DIR_UP");
            elsif fsm_state = ST_MOVING_DOWN then
                mon_check(current_dir = DIR_DOWN, "ST_MOVING_DOWN com current_dir /= DIR_DOWN");
            elsif fsm_state = ST_IDLE then
                mon_check(current_dir = DIR_IDLE, "ST_IDLE com current_dir /= DIR_IDLE");
            end if;

            if service_done = '1' then
                mon_check(fsm_state = ST_DOOR_OPENING, "service_done fora de ST_DOOR_OPENING");
                mon_check(serviced_floor = current_floor and serviced_dir = current_dir,
                          "serviced_floor/serviced_dir diferentes de current_floor/current_dir");
            end if;

            if start = '1' and out_of_service = '0' then
                if fsm_state = ST_DOOR_OPENING then
                    mon_check(service_done = '1', "ST_DOOR_OPENING sem service_done");
                end if;
                if v_prev_state = ST_DOOR_OPENING then
                    mon_check(fsm_state = ST_DOOR_OPEN, "ST_DOOR_OPENING nao foi para ST_DOOR_OPEN");
                end if;
                if v_prev_state = ST_DOOR_CLOSING then
                    mon_check(fsm_state /= ST_DOOR_CLOSING, "ST_DOOR_CLOSING durou mais de 1 ciclo");
                end if;
            end if;

            if not err_allowed then
                mon_check(invalid_floor_err = '0', "invalid_floor_err = '1' sem pedido invalido");
            end if;
        end if;
        v_prev_floor := current_floor;
        v_prev_state := fsm_state;
        mon_errors   <= v_count;
    end process p_monitor;

    p_stim : process
        variable v_err     : cycles_t      := 0;
        variable v_abort   : boolean       := false; -- Interrompe o cenário após atingir o limite de espera.
        variable v_steps   : cycles_t      := 0;     -- Mudanças de andar durante a espera pelo atendimento.
        variable v_door    : cycles_t      := 0;     -- Ciclos de porta aberta no último atendimento.
        variable v_min_flr : floor_valid_t := 0;
        variable v_max_flr : floor_valid_t := 0;
        variable v_path    : line;                   -- Andares visitados durante a espera pelo atendimento.
        variable v_err_ini : cycles_t      := 0;
        variable v_mon_ini : cycles_t      := 0;
        variable v_total   : cycles_t      := 0;

        procedure check (cond : boolean; msg : string) is
        begin
            assert cond report "FALHA: " & msg severity error;
            if not cond then
                v_err := v_err + 1;
            end if;
        end procedure;

        -- A bancada usa a borda de descida para aplicar entradas e observar saídas.
        procedure tick (n : cycles_t := 1) is
        begin
            for i in 1 to n loop
                wait until falling_edge(clk);
            end loop;
        end procedure;

        -- Mantém o reset síncrono em '1' por três ciclos e libera com start em '0'.
        procedure do_reset is
        begin
            start           <= '0';
            local_req_valid <= '0';
            reset           <= '1';
            tick(3);
            reset <= '0';
            tick;
        end procedure;

        procedure begin_scenario (name : string) is
        begin
            report "==== " & name;
            v_abort   := false;
            v_err_ini := v_err;
            v_mon_ini := mon_errors;
        end procedure;

        procedure end_scenario (name : string) is
            variable v_n : cycles_t;
        begin
            wait for 1 ns;
            v_n := (v_err - v_err_ini) + (mon_errors - v_mon_ini);
            if v_n = 0 then
                report name & ": OK";
            else
                report name & ": " & integer'image(v_n) & " falha(s)" severity error;
            end if;
            tick;
        end procedure;

        -- O pedido dura um ciclo e é amostrado pela PO na próxima borda de subida.
        procedure send_local_req (flr : floor_raw_t) is
        begin
            local_req_floor <= flr;
            local_req_valid <= '1';
            tick;
            local_req_valid <= '0';
        end procedure;

        -- Verifica invalid_floor_err antes e depois da borda de amostragem do pedido.
        procedure send_invalid_req (flr : floor_raw_t; tag : string) is
            variable v_seen : boolean := false;
        begin
            if v_abort then
                return;
            end if;
            local_req_floor <= flr;
            local_req_valid <= '1';
            wait for 1 ns;
            if invalid_floor_err = '1' then
                v_seen := true;
            end if;
            tick;
            if invalid_floor_err = '1' then
                v_seen := true;
            end if;
            local_req_valid <= '0';
            check(v_seen, tag & ": invalid_floor_err nao subiu para o pedido " & integer'image(flr));
        end procedure;

        -- Verifica se a cabine em ST_IDLE parte no ciclo seguinte ao pedido.
        procedure expect_departure (st : elevator_state_t; tag : string) is
        begin
            if v_abort then
                return;
            end if;
            tick;
            if fsm_state /= st then
                check(false, tag & ": elevador nao partiu (estado " &
                      elevator_state_t'image(fsm_state) &
                      "); conferir registro do pedido e has_req_* na PO");
                v_abort := true;
            end if;
        end procedure;

        procedure reset_range is
        begin
            v_min_flr := current_floor;
            v_max_flr := current_floor;
        end procedure;

        -- Aguarda service_done e confere o andar e o sentido do atendimento.
        -- mono restringe o movimento ao sentido DIR_UP ou DIR_DOWN. DIR_IDLE aceita ambos.
        procedure wait_service (flr  : floor_valid_t; dir : direction_t;
                                mono : direction_t; tag : string) is
            variable v_prev : floor_valid_t;
        begin
            if v_abort then
                return;
            end if;
            v_steps := 0;
            v_prev  := current_floor;
            deallocate(v_path);
            write(v_path, integer'image(current_floor));
            for i in 1 to C_TIMEOUT loop
                if current_floor /= v_prev then
                    v_steps := v_steps + 1;
                    write(v_path, " " & integer'image(current_floor));
                    if mono = DIR_UP then
                        check(current_floor > v_prev, tag & ": andar desceu de " &
                              integer'image(v_prev) & " para " & integer'image(current_floor));
                    elsif mono = DIR_DOWN then
                        check(current_floor < v_prev, tag & ": andar subiu de " &
                              integer'image(v_prev) & " para " & integer'image(current_floor));
                    end if;
                    v_prev := current_floor;
                end if;
                if current_floor < v_min_flr then
                    v_min_flr := current_floor;
                end if;
                if current_floor > v_max_flr then
                    v_max_flr := current_floor;
                end if;
                if service_done = '1' then
                    check(serviced_floor = flr, tag & ": atendeu o andar " &
                          integer'image(serviced_floor) & ", esperado " & integer'image(flr));
                    check(serviced_dir = dir, tag & ": serviced_dir = " &
                          direction_t'image(serviced_dir) & ", esperado " & direction_t'image(dir));
                    return;
                end if;
                tick;
            end loop;
            check(false, tag & ": nenhum atendimento no andar " & integer'image(flr) & " em " &
                  integer'image(C_TIMEOUT) & " ciclos (andar " & integer'image(current_floor) &
                  ", estado " & elevator_state_t'image(fsm_state) & ")");
            v_abort := true;
        end procedure;

        -- A partir de service_done, verifica um ciclo em ST_DOOR_OPENING,
        -- a permanência em ST_DOOR_OPEN e um ciclo em ST_DOOR_CLOSING.
        procedure check_door_cycle (flr : floor_valid_t; tag : string) is
        begin
            if v_abort then
                return;
            end if;
            check(fsm_state = ST_DOOR_OPENING, tag & ": esperado ST_DOOR_OPENING com service_done");
            tick;
            check(service_done = '0', tag & ": service_done durou mais de 1 ciclo");
            check(fsm_state = ST_DOOR_OPEN, tag & ": esperado ST_DOOR_OPEN depois de ST_DOOR_OPENING");
            v_door := 0;
            while fsm_state = ST_DOOR_OPEN and v_door < C_DOOR_MAX loop
                tick;
                v_door := v_door + 1;
            end loop;
            if fsm_state /= ST_DOOR_CLOSING then
                check(false, tag & ": porta nao fechou em " & integer'image(C_DOOR_MAX) &
                      " ciclos (estado " & elevator_state_t'image(fsm_state) &
                      "); conferir door_timer_done na PO");
                v_abort := true;
                return;
            end if;
            check(current_floor = flr, tag & ": andar mudou durante o ciclo de porta");
            tick;
            check(fsm_state /= ST_DOOR_CLOSING, tag & ": ST_DOOR_CLOSING durou mais de 1 ciclo");
        end procedure;

        -- Verifica que a cabine permanece no andar flr, em ST_IDLE e com DIR_IDLE, por n ciclos.
        procedure expect_idle (flr : floor_valid_t; n : cycles_t; tag : string) is
        begin
            if v_abort then
                return;
            end if;
            for i in 1 to n loop
                if fsm_state /= ST_IDLE or current_floor /= flr or
                   current_dir /= DIR_IDLE or service_done /= '0' then
                    check(false, tag & ": esperado ST_IDLE no andar " & integer'image(flr) &
                          " (estado " & elevator_state_t'image(fsm_state) & ", andar " &
                          integer'image(current_floor) & ", " &
                          direction_t'image(current_dir) & ")");
                    return;
                end if;
                tick;
            end loop;
        end procedure;

        procedure wait_floor (flr : floor_valid_t; st : elevator_state_t; tag : string) is
        begin
            if v_abort then
                return;
            end if;
            for i in 1 to C_TIMEOUT loop
                if current_floor = flr and fsm_state = st then
                    return;
                end if;
                tick;
            end loop;
            check(false, tag & ": elevador nao chegou ao andar " & integer'image(flr) & " em " &
                  elevator_state_t'image(st) & " (andar " & integer'image(current_floor) & ")");
            v_abort := true;
        end procedure;
    begin
        tick;

        begin_scenario("Cenario 1: inicializacao");
        do_reset;
        check(current_floor = 0, "C1: current_floor /= 0 apos reset");
        check(fsm_state = ST_IDLE, "C1: fsm_state /= ST_IDLE apos reset");
        check(current_dir = DIR_IDLE, "C1: current_dir /= DIR_IDLE apos reset");
        check(service_done = '0', "C1: service_done ativo apos reset");
        check(invalid_floor_err = '0', "C1: invalid_floor_err ativo apos reset");
        -- Com start em '1', um pedido pendente tiraria a FSM de ST_IDLE.
        start <= '1';
        expect_idle(0, C_STABLE, "C1: sem pedidos pendentes e com a porta fechada");
        end_scenario("Cenario 1");

        begin_scenario("Cenario 2: pedido local para o andar 10");
        do_reset;
        start <= '1';
        tick;
        send_local_req(10);
        expect_departure(ST_MOVING_UP, "C2");
        wait_service(10, DIR_UP, DIR_UP, "C2");
        if not v_abort then
            report "C2: andares percorridos: " & v_path.all;
            check(v_steps = 10, "C2: esperado passar pelos andares 1 a 10, houve " &
                  integer'image(v_steps) & " trocas de andar");
        end if;
        check_door_cycle(10, "C2");
        if not v_abort then
            report "C2: porta aberta por " & integer'image(v_door) & " ciclo(s)";
        end if;
        expect_idle(10, C_STABLE, "C2: depois do atendimento");
        end_scenario("Cenario 2");

        begin_scenario("Cenario 3: pedidos locais para 5, 12 e 20");
        do_reset;
        start <= '1';
        tick;
        send_local_req(5);
        send_local_req(12);
        send_local_req(20);
        wait_service(5, DIR_UP, DIR_UP, "C3 andar 5");
        check_door_cycle(5, "C3 andar 5");
        reset_range;
        wait_service(12, DIR_UP, DIR_UP, "C3 andar 12");
        check_door_cycle(12, "C3 andar 12");
        wait_service(20, DIR_UP, DIR_UP, "C3 andar 20");
        check_door_cycle(20, "C3 andar 20");
        if not v_abort then
            check(v_min_flr = 5, "C3: voltou para baixo do andar 5 (min " &
                  integer'image(v_min_flr) & ")");
        end if;
        expect_idle(20, C_STABLE, "C3: depois do ultimo atendimento");
        end_scenario("Cenario 3");

        begin_scenario("Cenario 4: pedidos para 22 e 8 durante a subida");
        do_reset;
        start <= '1';
        tick;
        send_local_req(15);
        wait_floor(12, ST_MOVING_UP, "C4");
        send_local_req(22);
        send_local_req(8);
        wait_service(15, DIR_UP, DIR_UP, "C4 andar 15");
        check_door_cycle(15, "C4 andar 15");
        reset_range;
        wait_service(22, DIR_UP, DIR_UP, "C4 andar 22 antes do 8");
        check_door_cycle(22, "C4 andar 22");
        wait_service(8, DIR_DOWN, DIR_DOWN, "C4 andar 8 depois de inverter");
        check_door_cycle(8, "C4 andar 8");
        if not v_abort then
            check(v_min_flr = 8 and v_max_flr = 22, "C4: saiu da faixa 8 a 22 (min " &
                  integer'image(v_min_flr) & ", max " & integer'image(v_max_flr) & ")");
        end if;
        expect_idle(8, C_STABLE, "C4: depois do ultimo atendimento");
        end_scenario("Cenario 4");

        begin_scenario("Cenario 10a: limites dos andares 0 e 32");
        do_reset;
        start <= '1';
        tick;
        send_local_req(0);
        wait_service(0, DIR_IDLE, DIR_IDLE, "C10a pedido no andar 0");
        if not v_abort then
            check(v_steps = 0, "C10a: elevador se moveu para atender o andar 0");
        end if;
        check_door_cycle(0, "C10a andar 0");
        expect_idle(0, C_STABLE, "C10a: no andar 0");
        send_local_req(32);
        wait_service(32, DIR_UP, DIR_UP, "C10a subida ate 32");
        check_door_cycle(32, "C10a andar 32");
        expect_idle(32, C_STABLE, "C10a: no andar 32");
        send_local_req(32);
        wait_service(32, DIR_IDLE, DIR_IDLE, "C10a pedido no andar 32");
        if not v_abort then
            check(v_steps = 0, "C10a: elevador se moveu para atender o andar 32");
        end if;
        check_door_cycle(32, "C10a andar 32");
        expect_idle(32, C_STABLE, "C10a: no andar 32");
        send_local_req(0);
        wait_service(0, DIR_DOWN, DIR_DOWN, "C10a descida ate 0");
        check_door_cycle(0, "C10a andar 0");
        expect_idle(0, C_STABLE, "C10a: de volta ao andar 0");
        end_scenario("Cenario 10a");

        begin_scenario("Cenario 10b: pedidos locais invalidos (33 e 63)");
        do_reset;
        start <= '1';
        tick;
        err_allowed <= true;
        send_invalid_req(33, "C10b");
        expect_idle(0, C_STABLE, "C10b: pedido para o andar 33 deveria ser ignorado");
        send_invalid_req(63, "C10b");
        expect_idle(0, C_STABLE, "C10b: pedido para o andar 63 deveria ser ignorado");
        end_scenario("Cenario 10b");

        tick(2);
        wait for 1 ns;
        v_total  := v_err + mon_errors;
        sim_done <= true;
        if v_total = 0 then
            report "Simulacao concluida com sucesso." severity note;
        else
            report "Simulacao concluida com " & integer'image(v_total) & " falha(s)." severity failure;
        end if;
        wait;
    end process p_stim;
end architecture sim;
