`timescale 1ns/1ps

module tb_coherent_averaging_vep;

    localparam int DATA_WIDTH    = 16;
    localparam int FS_HZ         = 1000;
    localparam int EPOCH_MS      = 500;
    localparam int N_EPOCHS      = 500;
    localparam int EPOCH_SAMPLES = (FS_HZ * EPOCH_MS) / 1000; // 500
    localparam int ADDR_WIDTH    = $clog2(EPOCH_SAMPLES);

    logic clk;
    logic reset;
    logic start;
    logic stim_trigger;
    logic adc_valid;
    logic signed [DATA_WIDTH-1:0] adc_data;

    logic out_valid;
    logic [ADDR_WIDTH-1:0] out_addr;
    logic signed [DATA_WIDTH-1:0] out_data;
    logic done;

    logic signed [DATA_WIDTH-1:0] avg_wave [0:EPOCH_SAMPLES-1];
    integer out_seen;

    coherent_averaging_vep #(
        .DATA_WIDTH(DATA_WIDTH),
        .FS_HZ(FS_HZ),
        .EPOCH_MS(EPOCH_MS),
        .N_EPOCHS(N_EPOCHS)
    ) dut (
        .clk          (clk),
        .reset        (reset),
        .start        (start),
        .stim_trigger (stim_trigger),
        .adc_valid    (adc_valid),
        .adc_data     (adc_data),
        .out_valid    (out_valid),
        .out_addr     (out_addr),
        .out_data     (out_data),
        .done         (done)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk; // период 10 нс

    // Искусственный ВП: два компонента
    function automatic integer vep_value(input integer idx);
        if (idx >= 100 && idx < 150)
            return 1000;
        else if (idx >= 200 && idx < 260)
            return -700;
        else
            return 0;
    endfunction

    // Сбор выходной усреднённой волны
    always @(negedge clk) begin
        if (out_valid) begin
            avg_wave[out_addr] = out_data;
            out_seen = out_seen + 1;
        end
    end

    integer e, j;
    integer noise;
    integer expected;
    integer err;
    integer max_err;

    initial begin
        reset         = 1'b1;
        start         = 1'b0;
        stim_trigger  = 1'b0;
        adc_valid     = 1'b0;
        adc_data      = '0;
        out_seen      = 0;
        max_err       = 0;

        #50 reset = 1'b0;
        #20;

        // Запуск нового цикла усреднения
        start = 1'b1;
        #10 start = 1'b0;
        #20;

        for (e = 0; e < N_EPOCHS; e = e + 1) begin
            // Импульс стимула: начало эпохи
            @(negedge clk);
            stim_trigger = 1'b1;
            @(negedge clk);
            stim_trigger = 1'b0;

            // Подача 500 отсчётов эпохи
            for (j = 0; j < EPOCH_SAMPLES; j = j + 1) begin
                @(negedge clk);
                adc_valid = 1'b1;

                // Детерминированный шум ±200 с нулевым средним по 500 эпохам
                noise = ((e + j) % 2) ? 200 : -200;
                adc_data = vep_value(j) + noise;
            end

            @(negedge clk);
            adc_valid = 1'b0;
            adc_data  = '0;

            // Дать FSM вернуться в IDLE перед следующим стимулом
            repeat (3) @(negedge clk);
        end

        wait (done == 1'b1);
        @(negedge clk);
        #20;

        $display("out_seen = %0d (ожидалось %0d)", out_seen, EPOCH_SAMPLES);

        for (j = 0; j < EPOCH_SAMPLES; j = j + 1) begin
            expected = vep_value(j);
            err = avg_wave[j] - expected;
            if (err < 0) err = -err;
            if (err > max_err) max_err = err;
        end

        $display("Максимальная абсолютная ошибка = %0d", max_err);

        if (out_seen == EPOCH_SAMPLES && max_err <= 2)
            $display("ТЕСТ ПРОЙДЕН: когерентное усреднение 500 эпох работает.");
        else
            $display("ТЕСТ НЕ ПРОЙДЕН.");

        $stop;
    end

endmodule