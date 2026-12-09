library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package elevator_pkg is
    -- Constantes do sistema (33 andares: 0 a 32; 6 bits suportam 0 a 63)
    constant NUM_FLOORS     : natural := 33;
    constant MIN_FLOOR      : natural := 0;
    constant MAX_FLOOR      : natural := 32;
    constant NUM_ELEVATORS  : natural := 3;
    constant FLOOR_WIDTH    : natural := 6;
    constant ELEV_ID_WIDTH  : natural := 2; -- 0, 1, 2 (3 = invalido/nenhum)
    constant DOOR_OPEN_TIME : natural := 3; -- bordas com contagem habilitada

    -- Subtipos com faixa definida (evita desconto por integer sem faixa)
    subtype floor_raw_t   is integer range 0 to 63;
    subtype floor_valid_t is integer range 0 to 32;
    subtype elev_id_t     is integer range 0 to 3;

    -- Vetor de chamadas por andar (bit i = andar i)
    subtype request_vector_t is std_logic_vector(MAX_FLOOR downto MIN_FLOOR);

    -- Direcao de deslocamento do elevador
    type direction_t is (
        DIR_IDLE,
        DIR_UP,
        DIR_DOWN
    );

    -- Estados da FSM de cada elevador individual
    type elevator_state_t is (
        ST_IDLE,
        ST_MOVING_UP,
        ST_MOVING_DOWN,
        ST_DOOR_OPENING,
        ST_DOOR_OPEN,
        ST_DOOR_CLOSING,
        ST_OUT_OF_SERVICE
    );

    -- Tipos auxiliares para arrays de 3 elevadores (facilita portas do escalonador)
    type floor_array_t is array (0 to NUM_ELEVATORS - 1) of floor_valid_t;
    type dir_array_t   is array (0 to NUM_ELEVATORS - 1) of direction_t;
    type state_array_t is array (0 to NUM_ELEVATORS - 1) of elevator_state_t;

    -- Funcao auxiliar de validacao de andar
    function is_valid_floor(f : floor_raw_t) return boolean;

end package elevator_pkg;

package body elevator_pkg is
    function is_valid_floor(f : floor_raw_t) return boolean is
    begin
        return (f >= MIN_FLOOR) and (f <= MAX_FLOOR);
    end function is_valid_floor;
end package body elevator_pkg;
