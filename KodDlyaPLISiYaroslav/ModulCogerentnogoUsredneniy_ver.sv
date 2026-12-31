`timescale 1ns/1ps

module coherent_averaging_vep #(
    parameter int DATA_WIDTH      = 16,   // разрядность АЦП, signed
    parameter int FS_HZ           = 1000, // частота дискретизации, Гц
    parameter int EPOCH_MS        = 500,  // длительность эпохи, мс
    parameter int N_EPOCHS        = 500,  // число усредняемых эпох
    parameter int EPOCH_SAMPLES   = (FS_HZ * EPOCH_MS) / 1000,
    parameter int SUM_WIDTH       = DATA_WIDTH + $clog2(N_EPOCHS),
    parameter int ADDR_WIDTH      = (EPOCH_SAMPLES <= 1) ? 1 : $clog2(EPOCH_SAMPLES),
    parameter int EPOCH_CNT_WIDTH = $clog2(N_EPOCHS + 1)
)(
    input  logic clk,
    input  logic reset,
    input  logic start,                 // импульс начала нового цикла усреднения
    input  logic stim_trigger,          // импульс стимула (синхронизация эпохи)
    input  logic adc_valid,             // строб готовности отсчёта АЦП
    input  logic signed [DATA_WIDTH-1:0] adc_data,

    output logic out_valid,             // строб выходного отсчёта усреднённой волны
    output logic [ADDR_WIDTH-1:0] out_addr,
    output logic signed [DATA_WIDTH-1:0] out_data,
    output logic done
);

    typedef enum logic [1:0] {
        IDLE,
        ACQUIRE,
        OUTPUT,
        FINISH
    } state_t;

    state_t state;

    // Аккумулятор на каждый временной отсчёт эпохи
    logic signed [SUM_WIDTH-1:0] acc [0:EPOCH_SAMPLES-1];

    logic [ADDR_WIDTH-1:0]      sample_idx;
    logic [ADDR_WIDTH-1:0]      out_idx;
    logic [EPOCH_CNT_WIDTH-1:0] epoch_count;

    logic stim_trigger_d;
    wire  stim_rise = stim_trigger && !stim_trigger_d;

    integer i;

    always_ff @(posedge clk or posedge reset) begin
        if (reset) begin
            for (i = 0; i < EPOCH_SAMPLES; i = i + 1)
                acc[i] <= '0;

            state           <= IDLE;
            sample_idx      <= '0;
            out_idx         <= '0;
            epoch_count     <= '0;
            stim_trigger_d  <= 1'b0;
            out_valid       <= 1'b0;
            out_addr        <= '0;
            out_data        <= '0;
            done            <= 1'b0;

        end else begin
            stim_trigger_d <= stim_trigger;

            if (start) begin
                for (i = 0; i < EPOCH_SAMPLES; i = i + 1)
                    acc[i] <= '0;

                state        <= IDLE;
                sample_idx   <= '0;
                out_idx      <= '0;
                epoch_count  <= '0;
                out_valid    <= 1'b0;
                out_addr     <= '0;
                out_data     <= '0;
                done         <= 1'b0;

            end else begin
                case (state)

                    IDLE: begin
                        out_valid <= 1'b0;
                        done      <= 1'b0;

                        if (stim_rise) begin
                            sample_idx <= '0;
                            state      <= ACQUIRE;
                        end
                    end

                    ACQUIRE: begin
                        out_valid <= 1'b0;

                        if (adc_valid) begin
                            // Знаковое расширение adc_data до SUM_WIDTH
                            acc[sample_idx] <= acc[sample_idx] +
                                {{(SUM_WIDTH-DATA_WIDTH){adc_data[DATA_WIDTH-1]}}, adc_data};

                            if (sample_idx == EPOCH_SAMPLES - 1) begin
                                sample_idx <= '0;

                                if (epoch_count == N_EPOCHS - 1) begin
                                    out_idx <= '0;
                                    state   <= OUTPUT;
                                end else begin
                                    epoch_count <= epoch_count + 1'b1;
                                    state       <= IDLE;
                                end
                            end else begin
                                sample_idx <= sample_idx + 1'b1;
                            end
                        end
                    end

                    OUTPUT: begin
                        out_valid <= 1'b1;
                        out_addr  <= out_idx;
                        // Для симуляции допустимо деление на константу.
                        // Для синтеза лучше заменить на умножение на обратный коэффициент.
                        out_data  <= $signed(acc[out_idx]) / N_EPOCHS;

                        if (out_idx == EPOCH_SAMPLES - 1) begin
                            state <= FINISH;
                            done  <= 1'b1;
                        end else begin
                            out_idx <= out_idx + 1'b1;
                        end
                    end

                    FINISH: begin
                        out_valid <= 1'b0;
                        done      <= 1'b1;
                    end

                    default: state <= IDLE;
                endcase
            end
        end
    end

endmodule