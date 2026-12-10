library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;

-- [Integrante 4] Top-Level do sistema completo (3 elevadores + escalonador global)
entity building_controller is
    port (
        clk               : in  std_logic;
        reset             : in  std_logic;
        start             : in  std_logic;
        done              : out std_logic;

        -- Controle de manutencao por elevador
        out_of_service    : in  std_logic_vector(0 to NUM_ELEVATORS - 1);

        -- Chamadas externas (hall)
        ext_call_floor    : in  floor_raw_t;
        ext_call_dir      : in  direction_t;
        ext_call_valid    : in  std_logic;

        -- Chamadas internas (cabine de cada elevador)
        local_req_floor   : in  floor_raw_t;
        local_req_elev    : in  elev_id_t;
        local_req_valid   : in  std_logic;

        -- Saidas de observabilidade do sistema
        elev_floor        : out floor_array_t;
        elev_dir          : out dir_array_t;
        elev_state        : out state_array_t;
        invalid_floor_err : out std_logic
    );
end entity building_controller;

architecture structural of building_controller is
    signal s_elev_floor        : floor_array_t;
    signal s_elev_dir          : dir_array_t;
    signal s_elev_state        : state_array_t;
    signal s_service_done      : std_logic_vector(0 to NUM_ELEVATORS - 1);
    signal s_serviced_floor    : floor_array_t;
    signal s_serviced_dir      : dir_array_t;

    signal s_assign_floor      : floor_array_t;
    signal s_assign_dir        : dir_array_t;
    signal s_assign_valid      : std_logic_vector(0 to NUM_ELEVATORS - 1);
    signal s_pending_up        : request_vector_t;
    signal s_pending_down      : request_vector_t;

    signal s_local_valid_vec   : std_logic_vector(0 to NUM_ELEVATORS - 1);
    signal s_elev_err_vec      : std_logic_vector(0 to NUM_ELEVATORS - 1);
    signal s_sched_err         : std_logic;
begin
    -- Demux simples para chamada interna da cabine
    gen_local_valid : for i in 0 to NUM_ELEVATORS - 1 generate
        s_local_valid_vec(i) <= local_req_valid when (local_req_elev = i) else '0';
    end generate gen_local_valid;

    -- Instanciacao dos 3 elevadores (E0, E1, E2)
    gen_elevators : for i in 0 to NUM_ELEVATORS - 1 generate
        u_elev : entity work.elevator_controller
            port map (
                clk               => clk,
                reset             => reset,
                start             => start,
                out_of_service    => out_of_service(i),
                local_req_floor   => local_req_floor,
                local_req_valid   => s_local_valid_vec(i),
                ext_assign_floor  => s_assign_floor(i),
                ext_assign_dir    => s_assign_dir(i),
                ext_assign_valid  => s_assign_valid(i),
                current_floor     => s_elev_floor(i),
                current_dir       => s_elev_dir(i),
                fsm_state         => s_elev_state(i),
                service_done      => s_service_done(i),
                serviced_floor    => s_serviced_floor(i),
                serviced_dir      => s_serviced_dir(i),
                invalid_floor_err => s_elev_err_vec(i)
            );
    end generate gen_elevators;

    -- Instanciacao do escalonador global
    u_scheduler : entity work.global_scheduler
        port map (
            clk               => clk,
            reset             => reset,
            start             => start,
            out_of_service    => out_of_service,
            ext_call_floor    => ext_call_floor,
            ext_call_dir      => ext_call_dir,
            ext_call_valid    => ext_call_valid,
            elev_floor        => s_elev_floor,
            elev_dir          => s_elev_dir,
            elev_state        => s_elev_state,
            elev_service_done => s_service_done,
            elev_serviced_flr => s_serviced_floor,
            elev_serviced_dir => s_serviced_dir,
            assign_floor      => s_assign_floor,
            assign_dir        => s_assign_dir,
            assign_valid      => s_assign_valid,
            pending_up_vec    => s_pending_up,
            pending_down_vec  => s_pending_down,
            invalid_call_err  => s_sched_err,
            done              => done
        );

    elev_floor        <= s_elev_floor;
    elev_dir          <= s_elev_dir;
    elev_state        <= s_elev_state;
    invalid_floor_err <= s_sched_err or s_elev_err_vec(0) or s_elev_err_vec(1) or s_elev_err_vec(2);
end architecture structural;
