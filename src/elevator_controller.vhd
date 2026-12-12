library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;

-- Controlador individual que integra a PO e a PC da cabine.
entity elevator_controller is
    port (
        clk               : in  std_logic;
        reset             : in  std_logic;
        start             : in  std_logic;
        out_of_service    : in  std_logic;

        -- Pedidos locais da cabine.
        local_req_floor   : in  floor_raw_t;
        local_req_valid   : in  std_logic;

        -- Atribuição do escalonador global.
        ext_assign_floor  : in  floor_valid_t;
        ext_assign_dir    : in  direction_t;
        ext_assign_valid  : in  std_logic;

        -- Estado da cabine e confirmação de atendimento para o escalonador.
        current_floor     : out floor_valid_t;
        current_dir       : out direction_t;
        fsm_state         : out elevator_state_t;
        service_done      : out std_logic;
        serviced_floor    : out floor_valid_t;
        serviced_dir      : out direction_t;
        invalid_floor_err : out std_logic
    );
end entity elevator_controller;

architecture structural of elevator_controller is
    signal s_current_floor   : floor_valid_t;
    signal s_current_dir     : direction_t;
    signal s_has_req_here    : std_logic;
    signal s_has_req_above   : std_logic;
    signal s_has_req_below   : std_logic;
    signal s_door_timer_done : std_logic;
    signal s_ext_assign_valid : std_logic;

    signal s_cmd_inc_floor    : std_logic;
    signal s_cmd_dec_floor    : std_logic;
    signal s_cmd_set_dir      : direction_t;
    signal s_cmd_load_dir     : std_logic;
    signal s_cmd_clear_floor  : std_logic;
    signal s_cmd_door_cnt_rst : std_logic;
    signal s_cmd_door_cnt_en  : std_logic;
begin
    -- Uma atribuição recebida na borda de confirmação do mesmo andar já conta como
    -- atendida no escalonador. O controlador bloqueia seu registro na PO.
    s_ext_assign_valid <= '0' when s_cmd_clear_floor = '1'
                                  and ext_assign_floor = s_current_floor
                          else ext_assign_valid;

    u_datapath : entity work.elevator_datapath
        port map (
            clk               => clk,
            reset             => reset,
            out_of_service    => out_of_service,
            local_req_floor   => local_req_floor,
            local_req_valid   => local_req_valid,
            ext_assign_floor  => ext_assign_floor,
            ext_assign_dir    => ext_assign_dir,
            ext_assign_valid  => s_ext_assign_valid,
            cmd_inc_floor     => s_cmd_inc_floor,
            cmd_dec_floor     => s_cmd_dec_floor,
            cmd_set_dir       => s_cmd_set_dir,
            cmd_load_dir      => s_cmd_load_dir,
            cmd_clear_floor   => s_cmd_clear_floor,
            cmd_door_cnt_rst  => s_cmd_door_cnt_rst,
            cmd_door_cnt_en   => s_cmd_door_cnt_en,
            current_floor     => s_current_floor,
            current_dir       => s_current_dir,
            has_req_here      => s_has_req_here,
            has_req_above     => s_has_req_above,
            has_req_below     => s_has_req_below,
            door_timer_done   => s_door_timer_done,
            invalid_floor_err => invalid_floor_err
        );

    u_control : entity work.elevator_control_unit
        port map (
            clk              => clk,
            reset            => reset,
            start            => start,
            out_of_service   => out_of_service,
            current_floor    => s_current_floor,
            current_dir      => s_current_dir,
            has_req_here     => s_has_req_here,
            has_req_above    => s_has_req_above,
            has_req_below    => s_has_req_below,
            door_timer_done  => s_door_timer_done,
            cmd_inc_floor    => s_cmd_inc_floor,
            cmd_dec_floor    => s_cmd_dec_floor,
            cmd_set_dir      => s_cmd_set_dir,
            cmd_load_dir     => s_cmd_load_dir,
            cmd_clear_floor  => s_cmd_clear_floor,
            cmd_door_cnt_rst => s_cmd_door_cnt_rst,
            cmd_door_cnt_en  => s_cmd_door_cnt_en,
            fsm_state        => fsm_state,
            service_done     => service_done,
            serviced_floor   => serviced_floor,
            serviced_dir     => serviced_dir
        );

    current_floor <= s_current_floor;
    current_dir   <= s_current_dir;
end architecture structural;
