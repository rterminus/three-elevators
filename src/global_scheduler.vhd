library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.elevator_pkg.all;

-- [Integrante 3] Escalonador Global (PO + PC internas)
entity global_scheduler is
    port (
        clk               : in  std_logic;
        reset             : in  std_logic;
        start             : in  std_logic;

        -- Chamadas externas vindas dos halls dos andares
        ext_call_floor    : in  floor_raw_t;
        ext_call_dir      : in  direction_t; -- DIR_UP ou DIR_DOWN
        ext_call_valid    : in  std_logic;

        -- Estado atual dos 3 elevadores (E0, E1, E2)
        elev_floor        : in  floor_array_t;
        elev_dir          : in  dir_array_t;
        elev_state        : in  state_array_t;

        -- Confirmacao de atendimento concluido por cada elevador
        elev_service_done : in  std_logic_vector(0 to NUM_ELEVATORS - 1);
        elev_serviced_flr : in  floor_array_t;
        elev_serviced_dir : in  dir_array_t;

        -- Saidas de atribuicao individual por elevador (E0, E1, E2)
        assign_floor      : out floor_array_t;
        assign_dir        : out dir_array_t;
        assign_valid      : out std_logic_vector(0 to NUM_ELEVATORS - 1);

        -- Status global do escalonador
        pending_up_vec    : out request_vector_t;
        pending_down_vec  : out request_vector_t;
        invalid_call_err  : out std_logic;
        done              : out std_logic
    );
end entity global_scheduler;

architecture rtl of global_scheduler is
begin
    -- TODO [Integrante 3]: Implementar PO (registros de chamadas pendentes/atribuidas,
    -- calculo de custo/distancia, contadores de idade anti-starvation) e PC (FSM de atribuicao).
    assign_floor     <= (others => 0);
    assign_dir       <= (others => DIR_IDLE);
    assign_valid     <= (others => '0');
    pending_up_vec   <= (others => '0');
    pending_down_vec <= (others => '0');
    invalid_call_err <= '0';
    done             <= '1';
end architecture rtl;
