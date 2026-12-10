library ieee;
use ieee.std_logic_1164.all;
use std.env.all;
use work.elevator_pkg.all;

entity tb_building_controller is
    generic (SCENARIO : integer range 1 to 12 := 1);
end entity;

architecture sim of tb_building_controller is
    constant CLK_PERIOD : time := 10 ns;
    constant WAIT_LIMIT : positive := 1200;
    constant HALL_UP    : direction_t := DIR_UP;
    constant HALL_DOWN  : direction_t := DIR_DOWN;
    constant NO_OWNER   : integer := -1;

    subtype elevator_index_t is integer range 0 to NUM_ELEVATORS - 1;
    subtype owner_t is integer range NO_OWNER to NUM_ELEVATORS - 1;
    subtype count_t is integer range 0 to 30000;
    subtype hall_direction_t is direction_t range HALL_UP to HALL_DOWN;
    subtype elevator_bits_t is std_logic_vector(elevator_index_t);
    type hall_flags_t is array (hall_direction_t, floor_valid_t) of boolean;
    type hall_owners_t is array (hall_direction_t, floor_valid_t) of owner_t;
    type hall_counts_t is array (hall_direction_t, floor_valid_t) of count_t;
    type cabin_flags_t is array (elevator_index_t, floor_valid_t) of boolean;
    type cabin_counts_t is array (elevator_index_t, floor_valid_t) of count_t;
    type hall_request_t is record
        floor : floor_valid_t;
        dir   : hall_direction_t;
    end record;
    type hall_requests_t is array (positive range <>) of hall_request_t;
    constant BURST : hall_requests_t := ((3, HALL_UP), (11, HALL_DOWN),
                                        (19, HALL_UP), (27, HALL_DOWN));

    signal clk             : std_logic := '0';
    signal reset           : std_logic := '1';
    signal start           : std_logic := '0';
    signal done            : std_logic;
    signal out_of_service  : elevator_bits_t := (others => '0');
    signal ext_call_floor  : floor_raw_t := 0;
    signal ext_call_dir    : direction_t := DIR_IDLE;
    signal ext_call_valid  : std_logic := '0';
    signal local_req_floor : floor_raw_t := 0;
    signal local_req_elev  : elev_id_t := 0;
    signal local_req_valid : std_logic := '0';
    signal elev_floor      : floor_array_t;
    signal elev_dir        : dir_array_t;
    signal elev_state      : state_array_t;
    signal invalid_error   : std_logic;

    signal clock_count    : count_t := 0;
    signal pending_calls  : hall_flags_t := (others => (others => false));
    signal last_owner     : hall_owners_t := (others => (others => NO_OWNER));
    signal hall_services  : hall_counts_t := (others => (others => 0));
    signal hall_wait      : hall_counts_t := (others => (others => 0));
    signal cabin_services : cabin_counts_t := (others => (others => 0));
    signal open_count     : count_t := 0;

    function hall_is_valid(floor : floor_raw_t; dir : direction_t) return boolean is
    begin
        return is_valid_floor(floor)
            and ((dir = HALL_UP and floor < MAX_FLOOR)
                or (dir = HALL_DOWN and floor > MIN_FLOOR));
    end function;

    function call_name(floor : floor_valid_t; dir : hall_direction_t) return string is
    begin
        return "andar " & floor_valid_t'image(floor) & " " & direction_t'image(dir);
    end function;
begin
    clk <= not clk after CLK_PERIOD / 2;

    dut : entity work.building_controller
        port map (
            clk               => clk,
            reset             => reset,
            start             => start,
            done              => done,
            out_of_service    => out_of_service,
            ext_call_floor    => ext_call_floor,
            ext_call_dir      => ext_call_dir,
            ext_call_valid    => ext_call_valid,
            local_req_floor   => local_req_floor,
            local_req_elev    => local_req_elev,
            local_req_valid   => local_req_valid,
            elev_floor        => elev_floor,
            elev_dir          => elev_dir,
            elev_state        => elev_state,
            invalid_floor_err => invalid_error
        );

    -- Leitura somente. O DUT vem antes do processo para que os sinais ja estejam elaborados.
    monitor : process
        alias assign_valid is << signal .tb_building_controller.dut.s_assign_valid : elevator_bits_t >>;
        alias assign_floor is << signal .tb_building_controller.dut.s_assign_floor : floor_array_t >>;
        alias assign_dir is << signal .tb_building_controller.dut.s_assign_dir : dir_array_t >>;
        alias service_done is << signal .tb_building_controller.dut.s_service_done : elevator_bits_t >>;
        alias serviced_floor is << signal .tb_building_controller.dut.s_serviced_floor : floor_array_t >>;
        alias pending_up is << signal .tb_building_controller.dut.s_pending_up : request_vector_t >>;
        alias pending_down is << signal .tb_building_controller.dut.s_pending_down : request_vector_t >>;
        alias e0_inc is << signal .tb_building_controller.dut.gen_elevators(0).u_elev.s_cmd_inc_floor : std_logic >>;
        alias e0_dec is << signal .tb_building_controller.dut.gen_elevators(0).u_elev.s_cmd_dec_floor : std_logic >>;
        alias e1_inc is << signal .tb_building_controller.dut.gen_elevators(1).u_elev.s_cmd_inc_floor : std_logic >>;
        alias e1_dec is << signal .tb_building_controller.dut.gen_elevators(1).u_elev.s_cmd_dec_floor : std_logic >>;
        alias e2_inc is << signal .tb_building_controller.dut.gen_elevators(2).u_elev.s_cmd_inc_floor : std_logic >>;
        alias e2_dec is << signal .tb_building_controller.dut.gen_elevators(2).u_elev.s_cmd_dec_floor : std_logic >>;

        variable outstanding   : hall_flags_t := (others => (others => false));
        variable owners        : hall_owners_t := (others => (others => NO_OWNER));
        variable accepted_at   : hall_counts_t := (others => (others => 0));
        variable cabin_pending : cabin_flags_t := (others => (others => false));
        variable acknowledged  : hall_flags_t;
        variable before_floor  : floor_array_t;
        variable before_state  : state_array_t;
        variable inc, dec      : elevator_bits_t;
        variable groups        : count_t;
        variable now_pending   : boolean;
        variable known_stop    : boolean;
        variable floor         : floor_valid_t;
        variable dir           : direction_t;
    begin
        wait until rising_edge(clk);
        if reset = '1' then
            outstanding   := (others => (others => false));
            owners        := (others => (others => NO_OWNER));
            accepted_at   := (others => (others => 0));
            cabin_pending := (others => (others => false));
            clock_count    <= 0;
            pending_calls  <= (others => (others => false));
            last_owner     <= (others => (others => NO_OWNER));
            hall_services  <= (others => (others => 0));
            hall_wait      <= (others => (others => 0));
            cabin_services <= (others => (others => 0));
            open_count     <= 0;
            wait for 1 ns;
            assert assign_valid = (elevator_bits_t'range => '0')
                and service_done = (elevator_bits_t'range => '0')
                and pending_up = (request_vector_t'range => '0')
                and pending_down = (request_vector_t'range => '0')
                report "Reset deixou uma atribuicao, um atendimento ou uma chamada pendente"
                severity failure;
        else
            assert clock_count < count_t'high - 1 report "Limite global de ciclos" severity failure;
            clock_count <= clock_count + 1;
            before_floor := elev_floor;
            before_state := elev_state;
            inc := (e0_inc, e1_inc, e2_inc);
            dec := (e0_dec, e1_dec, e2_dec);
            acknowledged := (others => (others => false));
            groups := 0;

            -- O escalonador recebe a confirmacao na borda que encerra a abertura.
            for e in elevator_index_t loop
                assert not (inc(e) = '1' and dec(e) = '1')
                    report "Comandos de movimento opostos para E" & integer'image(e) severity failure;
                assert not ((inc(e) = '1' and before_floor(e) = MAX_FLOOR)
                    or (dec(e) = '1' and before_floor(e) = MIN_FLOOR))
                    report "Comando de movimento alem do limite para E" & integer'image(e) severity failure;
                assert (service_done(e) = '1') = (before_state(e) = ST_DOOR_OPENING and
                    start = '1' and out_of_service(e) = '0')
                    report "Confirmacao de atendimento incoerente com a abertura da porta" severity failure;
                if service_done(e) = '1' then
                    floor := serviced_floor(e);
                    assert floor = before_floor(e)
                        report "Andar confirmado difere do andar da cabine" severity failure;
                    known_stop := cabin_pending(e, floor);
                    if known_stop then
                        cabin_pending(e, floor) := false;
                        cabin_services(e, floor) <= cabin_services(e, floor) + 1;
                    end if;
                    for sense in hall_direction_t loop
                        if outstanding(sense, floor) and owners(sense, floor) = e then
                            acknowledged(sense, floor) := true;
                            known_stop := true;
                        end if;
                    end loop;
                    assert known_stop report "Abertura sem pedido registrado em E" &
                        integer'image(e) & " no andar " & floor_valid_t'image(floor) severity failure;
                    groups := groups + 1;
                end if;
            end loop;
            open_count <= open_count + groups;

            -- A manutenção devolve a chamada à fila, sem concluir o atendimento.
            for sense in hall_direction_t loop
                for f in floor_valid_t loop
                    if owners(sense, f) /= NO_OWNER then
                        if out_of_service(owners(sense, f)) = '1' then
                            owners(sense, f) := NO_OWNER;
                        end if;
                    end if;
                end loop;
            end loop;

            if local_req_valid = '1' and local_req_elev <= elevator_index_t'high
                and is_valid_floor(local_req_floor) then
                cabin_pending(local_req_elev, local_req_floor) := true;
            end if;
            if ext_call_valid = '1' and hall_is_valid(ext_call_floor, ext_call_dir) then
                if not outstanding(ext_call_dir, ext_call_floor) then
                    outstanding(ext_call_dir, ext_call_floor) := true;
                    accepted_at(ext_call_dir, ext_call_floor) := clock_count + 1;
                end if;
            end if;

            -- As atribuicoes, pendencias e posicoes novas estabilizam apos a borda.
            wait for 1 ns;
            assert pending_down(MIN_FLOOR) = '0'
                report "O escalonador registrou chamada de descida no terreo" severity failure;
            assert pending_up(MAX_FLOOR) = '0'
                report "O escalonador registrou chamada de subida no ultimo andar" severity failure;
            for e in elevator_index_t loop
                assert abs(elev_floor(e) - before_floor(e)) <= 1
                    report "Movimento de mais de um andar por ciclo em E" & integer'image(e) severity failure;
                if before_state(e) = ST_MOVING_UP and elev_state(e) = ST_MOVING_UP then
                    assert elev_floor(e) = before_floor(e) + 1
                        report "Subida continua deve avancar um andar por ciclo" severity failure;
                elsif before_state(e) = ST_MOVING_DOWN and elev_state(e) = ST_MOVING_DOWN then
                    assert elev_floor(e) = before_floor(e) - 1
                        report "Descida continua deve recuar um andar por ciclo" severity failure;
                end if;
                if before_state(e) = ST_DOOR_OPENING or before_state(e) = ST_DOOR_OPEN
                    or before_state(e) = ST_DOOR_CLOSING then
                    assert elev_floor(e) = before_floor(e)
                        report "Movimento com a porta em operacao" severity failure;
                end if;

                if assign_valid(e) = '1' then
                    floor := assign_floor(e);
                    dir := assign_dir(e);
                    assert hall_is_valid(floor, dir)
                        report "Atribuicao de chamada invalida" severity failure;
                    assert outstanding(dir, floor) and owners(dir, floor) = NO_OWNER
                        report "Atribuicao sem chamada pendente ou duplicada: " & call_name(floor, dir)
                        severity failure;
                    assert before_state(e) /= ST_OUT_OF_SERVICE and out_of_service(e) = '0'
                        report "Chamada atribuida a elevador em manutencao" severity failure;
                    owners(dir, floor) := e;
                    last_owner(dir, floor) <= e;
                    report "ATRIBUICAO E" & integer'image(e) & ": " & call_name(floor, dir);
                end if;
            end loop;
            if SCENARIO = 3 then
                assert elev_floor(0) >= before_floor(0)
                    report "E0 recuou entre os destinos ascendentes" severity failure;
            elsif SCENARIO = 5 and (outstanding(HALL_UP, 7) or hall_services(HALL_UP, 7) /= 0) then
                assert elev_floor = (7, 0, 0)
                    report "Houve deslocamento para atender a chamada no mesmo andar" severity failure;
            end if;

            for sense in hall_direction_t loop
                for f in floor_valid_t loop
                    if sense = HALL_UP then
                        now_pending := pending_up(f) = '1';
                    else
                        now_pending := pending_down(f) = '1';
                    end if;
                    if acknowledged(sense, f) then
                        assert not now_pending
                            report "Porta abriu no elevador atribuido, mas a chamada nao foi baixada: "
                                & call_name(f, sense) severity failure;
                        hall_services(sense, f) <= hall_services(sense, f) + 1;
                        hall_wait(sense, f) <= clock_count - accepted_at(sense, f);
                        outstanding(sense, f) := false;
                        owners(sense, f) := NO_OWNER;
                        report "ATENDIMENTO " & call_name(f, sense) &
                            ": espera de " & count_t'image(clock_count - accepted_at(sense, f)) & " ciclos";
                    else
                        assert now_pending = outstanding(sense, f)
                            report "Pendencia inesperada, perdida ou baixada antes da abertura: "
                                & call_name(f, sense) severity failure;
                    end if;
                end loop;
            end loop;
            pending_calls <= outstanding;
        end if;
    end process;

    stimulus : process
        procedure step(n : positive := 1) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk);
                wait for 2 ns;
            end loop;
        end procedure;

        procedure reset_building is
        begin
            start <= '0';
            reset <= '1';
            out_of_service <= (others => '0');
            local_req_valid <= '0';
            ext_call_valid <= '0';
            step(3);
            reset <= '0';
            step;
        end procedure;

        procedure cabin(e : elevator_index_t; floor : floor_raw_t) is
        begin
            local_req_elev <= e;
            local_req_floor <= floor;
            local_req_valid <= '1';
            step;
            local_req_valid <= '0';
        end procedure;

        procedure hall(floor : floor_raw_t; dir : hall_direction_t) is
        begin
            ext_call_floor <= floor;
            ext_call_dir <= dir;
            ext_call_valid <= '1';
            step;
            ext_call_valid <= '0';
        end procedure;

        procedure wait_position(e : elevator_index_t; floor : floor_valid_t;
                                state : elevator_state_t) is
        begin
            for i in 1 to WAIT_LIMIT loop
                if elev_floor(e) = floor and elev_state(e) = state then
                    return;
                end if;
                step;
            end loop;
            assert false report "E" & integer'image(e) & " nao chegou ao andar " &
                floor_valid_t'image(floor) & " no estado " & elevator_state_t'image(state) &
                ". Ultima posicao: " & floor_valid_t'image(elev_floor(e)) &
                ", estado " & elevator_state_t'image(elev_state(e)) severity failure;
        end procedure;

        procedure complete_door_cycle(e : elevator_index_t; floor : floor_valid_t) is
        begin
            wait_position(e, floor, ST_DOOR_OPENING);
            step;
            assert elev_state(e) = ST_DOOR_OPEN report "Porta nao abriu por um ciclo" severity failure;
            wait_position(e, floor, ST_DOOR_CLOSING);
            step;
        end procedure;

        procedure wait_quiet is
        begin
            for i in 1 to WAIT_LIMIT loop
                if done = '1' and elev_state = (state_array_t'range => ST_IDLE) then
                    step(4);
                    assert done = '1' and elev_state = (state_array_t'range => ST_IDLE)
                        report "O sistema saiu do repouso sem novos pedidos" severity failure;
                    return;
                end if;
                step;
            end loop;
            assert false report "O sistema nao retornou a repouso" severity failure;
        end procedure;

        procedure wait_hall(floor : floor_valid_t; dir : hall_direction_t;
                            expected_owner : owner_t := NO_OWNER) is
        begin
            for i in 1 to WAIT_LIMIT loop
                if expected_owner /= NO_OWNER and last_owner(dir, floor) /= NO_OWNER then
                    assert last_owner(dir, floor) = expected_owner
                        report "Elevador incorreto para " & call_name(floor, dir) &
                            ": esperado E" & owner_t'image(expected_owner) &
                            ", observado E" & owner_t'image(last_owner(dir, floor)) severity failure;
                end if;
                if hall_services(dir, floor) = 1 then
                    return;
                end if;
                step;
            end loop;
            assert false report "Chamada externa sem atendimento: " & call_name(floor, dir) severity failure;
        end procedure;

        procedure check_cabin_service(e : elevator_index_t; floor : floor_valid_t) is
        begin
            assert cabin_services(e, floor) = 1 report "Cabine E" & integer'image(e) &
                " deveria atender uma unica vez no andar " & floor_valid_t'image(floor) severity failure;
        end procedure;

        procedure check_maintenance(return_early : boolean) is
        begin
            reset_building;
            out_of_service <= "011";
            start <= '1';
            hall(12, HALL_UP);
            wait_position(0, 1, ST_MOVING_UP);
            assert last_owner(HALL_UP, 12) = 0 severity failure;
            cabin(0, 20);
            if not return_early then
                -- Interrompe a abertura antes da borda de confirmação.
                wait_position(0, 12, ST_DOOR_OPENING);
            end if;
            out_of_service <= "101";
            wait_position(1, 1, ST_MOVING_UP);
            assert pending_calls(HALL_UP, 12) and last_owner(HALL_UP, 12) = 1
                report "Chamada não foi reatribuída a E1" severity failure;
            if return_early then
                out_of_service(0) <= '0';
            end if;
            wait_hall(12, HALL_UP, 1);
            assert done = '1' report "Chamada reatribuída ficou pendente" severity failure;
            out_of_service <= (others => '0');
            wait_quiet;
            check_cabin_service(0, 20);
            assert open_count = 2 and elev_floor = (20, 12, 0)
                report "Atendimento duplicado ou perda do pedido local" severity failure;
        end procedure;

        procedure check_maintenance_race(in_flight : boolean) is
        begin
            reset_building;
            hall(12, HALL_UP);
            start <= '1';
            -- idle -> scan -> eval -> assign; o pulso sai na próxima borda.
            step(3);
            if in_flight then
                step;
                assert last_owner(HALL_UP, 12) = 0
                    report "O pulso para E0 deveria estar em trânsito" severity failure;
            end if;
            out_of_service(0) <= '1';
            step;
            assert last_owner(HALL_UP, 12) = 1 or
                   (in_flight and last_owner(HALL_UP, 12) = 0)
                report "A entrada em manutenção não bloqueou o despacho para E0"
                severity failure;
            if last_owner(HALL_UP, 12) /= 1 then
                wait_position(1, 1, ST_MOVING_UP);
                assert last_owner(HALL_UP, 12) = 1 severity failure;
            end if;
            out_of_service(0) <= '0';
            wait_hall(12, HALL_UP, 1);
            wait_quiet;
            assert open_count = 1 and elev_floor = (0, 12, 0)
                report "Pulso concorrente provocou atendimento duplicado" severity failure;
        end procedure;

        variable next_floor  : floor_valid_t;
        variable active_cabs : count_t;
        variable near_inputs : count_t;
        variable overlap     : boolean;
    begin
        report "INICIO CENARIO " & integer'image(SCENARIO);
        reset_building;

        case SCENARIO is
            when 1 =>
                start <= '1';
                step(8);
                assert elev_floor = (floor_array_t'range => MIN_FLOOR) and
                    elev_dir = (dir_array_t'range => DIR_IDLE) and
                    elev_state = (state_array_t'range => ST_IDLE) and
                    done = '1' and invalid_error = '0' and open_count = 0
                    report "Reset nao deixou todas as cabines paradas no terreo e sem pedidos"
                    severity failure;

            when 2 =>
                start <= '1';
                cabin(0, 10);
                for f in 1 to 9 loop
                    wait_position(0, f, ST_MOVING_UP);
                end loop;
                complete_door_cycle(0, 10);
                wait_quiet;
                check_cabin_service(0, 10);

            when 3 =>
                start <= '1';
                cabin(0, 5);
                cabin(0, 12);
                cabin(0, 20);
                complete_door_cycle(0, 5);
                assert cabin_services(0, 12) = 0 and cabin_services(0, 20) = 0
                    report "Cabine deixou de priorizar o andar 5" severity failure;
                complete_door_cycle(0, 12);
                assert cabin_services(0, 20) = 0
                    report "Cabine deixou de priorizar o andar 12" severity failure;
                complete_door_cycle(0, 20);
                wait_quiet;
                check_cabin_service(0, 5);
                check_cabin_service(0, 12);
                check_cabin_service(0, 20);

            when 4 =>
                start <= '1';
                cabin(1, 18);
                wait_position(1, 15, ST_MOVING_UP);
                cabin(1, 22);
                cabin(1, 8);
                complete_door_cycle(1, 18);
                complete_door_cycle(1, 22);
                assert cabin_services(1, 8) = 0
                    report "E1 inverteu o sentido com pedido acima" severity failure;
                wait_position(1, 21, ST_MOVING_DOWN);
                complete_door_cycle(1, 8);
                wait_quiet;
                check_cabin_service(1, 22);
                check_cabin_service(1, 8);

            when 5 =>
                start <= '1';
                cabin(0, 7);
                wait_position(0, 7, ST_IDLE);
                hall(7, HALL_UP);
                wait_hall(7, HALL_UP, 0);
                wait_quiet;
                assert elev_floor = (7, 0, 0) report "Chamada no mesmo andar deslocou uma cabine"
                    severity failure;

            when 6 =>
                start <= '1';
                cabin(0, 2);
                cabin(1, 15);
                cabin(2, 28);
                wait_position(0, 2, ST_IDLE);
                wait_position(1, 15, ST_IDLE);
                wait_position(2, 28, ST_IDLE);
                hall(12, HALL_UP);
                wait_hall(12, HALL_UP, 1);
                wait_quiet;
                assert elev_floor = (2, 12, 28) report "Cabine incorreta se deslocou no cenario 6"
                    severity failure;

            when 7 =>
                start <= '1';
                cabin(1, 17);
                cabin(2, 25);
                wait_position(1, 17, ST_IDLE);
                wait_position(2, 25, ST_IDLE);
                cabin(0, 20);
                cabin(1, 0);
                wait_position(0, 4, ST_MOVING_UP);
                assert elev_floor(1) = 14 and elev_state(1) = ST_MOVING_DOWN
                    report "Precondicao de direcao: E1 deveria estar descendo no andar 14" severity failure;
                hall(9, HALL_UP);
                wait_hall(9, HALL_UP, 0);
                wait_quiet;
                check_cabin_service(0, 20);
                check_cabin_service(1, 0);

            when 8 =>
                start <= '1';
                cabin(0, 10);
                cabin(1, 18);
                cabin(2, 32);
                wait_position(0, 10, ST_IDLE);
                wait_position(1, 18, ST_IDLE);
                wait_position(2, 32, ST_IDLE);
                for i in BURST'range loop
                    hall(BURST(i).floor, BURST(i).dir);
                end loop;
                overlap := false;
                for i in 1 to WAIT_LIMIT loop
                    active_cabs := 0;
                    for e in elevator_index_t loop
                        if elev_state(e) = ST_MOVING_UP or elev_state(e) = ST_MOVING_DOWN then
                            active_cabs := active_cabs + 1;
                        end if;
                    end loop;
                    overlap := overlap or active_cabs >= 2;
                    exit when done = '1';
                    step;
                end loop;
                for i in BURST'range loop
                    wait_hall(BURST(i).floor, BURST(i).dir);
                end loop;
                assert overlap report "Nenhum movimento simultaneo no cenario concorrente" severity failure;
                wait_quiet;

                report "C08: reatribuição e retorno após o atendimento de E1";
                check_maintenance(false);
                report "C08: retorno de E0 enquanto E1 ainda possui a chamada";
                check_maintenance(true);
                report "C08: manutenção no despacho e no recebimento do pulso";
                check_maintenance_race(false);
                check_maintenance_race(true);

                report "C08: subida e descida no mesmo andar com uma única cabine";
                reset_building;
                out_of_service <= "011";
                hall(12, HALL_UP);
                hall(12, HALL_DOWN);
                start <= '1';
                wait_hall(12, HALL_UP, 0);
                wait_hall(12, HALL_DOWN, 0);
                out_of_service <= (others => '0');
                wait_quiet;
                assert open_count = 1 report "Dois sentidos causaram abertura extra" severity failure;

                report "C08: atribuição chega na borda de confirmação da porta";
                reset_building;
                hall(0, HALL_UP);
                start <= '1';
                step(2);
                cabin(0, 0);
                wait_position(0, 0, ST_DOOR_OPENING);
                assert last_owner(HALL_UP, 0) = 0 and open_count = 0
                    report "Atribuição e abertura deveriam ocorrer no mesmo ciclo" severity failure;
                wait_hall(0, HALL_UP, 0);
                wait_quiet;
                assert open_count = 1 report "Atribuição já atendida reabriu a porta" severity failure;

            when 9 =>
                start <= '1';
                cabin(0, 8);
                cabin(1, 12);
                cabin(2, 32);
                wait_position(0, 8, ST_IDLE);
                wait_position(1, 12, ST_IDLE);
                wait_position(2, 32, ST_IDLE);
                hall(10, HALL_UP);
                wait_hall(10, HALL_UP, 0);
                wait_quiet;
                assert elev_floor = (10, 12, 32) report "Cabine incorreta se deslocou no empate"
                    severity failure;

            when 10 =>
                start <= '1';
                for f in MAX_FLOOR + 1 to floor_raw_t'high loop
                    cabin(0, f);
                    hall(f, HALL_UP);
                    hall(f, HALL_DOWN);
                end loop;
                assert elev_floor = (0, 0, 0) and open_count = 0
                    report "Codigo invalido produziu movimento ou abertura" severity failure;
                hall(0, HALL_DOWN);
                hall(32, HALL_UP);
                wait_quiet;
                cabin(0, 32);
                complete_door_cycle(0, 32);
                wait_position(0, 32, ST_IDLE);
                cabin(0, 0);
                complete_door_cycle(0, 0);
                wait_quiet;
                check_cabin_service(0, 32);
                check_cabin_service(0, 0);

            when 11 =>
                start <= '1';
                cabin(0, 8);
                cabin(0, 16);
                cabin(1, 28);
                cabin(2, 32);
                wait_position(0, 5, ST_MOVING_UP);
                assert elev_state(1) = ST_MOVING_UP and elev_state(2) = ST_MOVING_UP
                    report "As tres cabines deveriam operar em paralelo antes dos novos pedidos"
                    severity failure;
                cabin(0, 12);
                hall(14, HALL_UP);
                hall(3, HALL_DOWN);
                complete_door_cycle(0, 8);
                assert cabin_services(0, 12) = 0 and cabin_services(0, 16) = 0
                    report "Cabine deixou de priorizar o pedido original para o andar 8" severity failure;
                complete_door_cycle(0, 12);
                assert cabin_services(0, 16) = 0
                    report "Cabine deixou de priorizar o pedido adicionado para o andar 12" severity failure;
                complete_door_cycle(0, 16);
                wait_hall(14, HALL_UP);
                wait_hall(3, HALL_DOWN);
                wait_quiet;
                check_cabin_service(0, 8);
                check_cabin_service(0, 12);
                check_cabin_service(0, 16);
                check_cabin_service(1, 28);
                check_cabin_service(2, 32);

            when 12 =>
                hall(30, HALL_DOWN);
                hall(2, HALL_UP);
                hall(4, HALL_UP);
                hall(6, HALL_UP);
                hall(8, HALL_UP);
                start <= '1';
                next_floor := 2;
                near_inputs := 0;
                for i in 1 to 4000 loop
                    exit when hall_services(HALL_DOWN, 30) = 1;
                    if pending_calls(HALL_UP, next_floor) then
                        step;
                    else
                        hall(next_floor, HALL_UP);
                        near_inputs := near_inputs + 1;
                    end if;
                    next_floor := 2 + (next_floor - 1) mod 7;
                end loop;
                assert hall_services(HALL_DOWN, 30) = 1
                    report "Andar 30 nao atendido durante a injecao continua de chamadas proximas"
                    severity failure;
                assert near_inputs >= 2
                    report "Cobertura insuficiente de novas chamadas proximas no cenario 12"
                    severity failure;
                report "C12 ESPERA ANDAR 30: " & count_t'image(hall_wait(HALL_DOWN, 30)) & " ciclos";
                wait_quiet;
        end case;

        report "APROVADO CENARIO " & integer'image(SCENARIO);
        finish;
        wait;
    end process;
end architecture;
