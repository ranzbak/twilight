# minimig_virtual_top.v without the Copper's words for Honig, Natty and the pointers (S09 steps 3, 2 and 4), for the comparisons with older ones: these lines do nothing while no such word comes, which ./cop_same.sh proves
s/^    \.eaga_n({eaga_n\[6:1\], mg_cop | (eaga_all ? eaga_hold : eaga_n\[0\])}),/    .eaga_n({eaga_n[6:1], eaga_all ? eaga_hold : eaga_n[0]}),/
s/(eaga_all | mg_cop)/(eaga_all)/
s/mg_busy && !mg_cop && /mg_busy \&\& /
/^wire         eaga_hn_hit;  /d
/^wire        eaga_hn_tgl, eaga_pt_hit;  /d
/^    \.x_tgl(eaga_hn_tgl), \.x_hit(eaga_pt_hit), /d
/^    \.eaga_pt_hit  (eaga_pt_hit      ),$/d
/^reg          mg_cop = 1'b0;$/d
/^    wire         mg_x_we;$/d
/^        mg_cop      <= mg_x_we || (mg_cop && mg_busy);$/d
/^        \.x_tgl(eaga_hn_tgl), \.x_hit(eaga_hn_hit), \.x_a(eaga_t_a), \.x_d(eaga_t_d), \.x_we(mg_x_we),$/d
/^    \.eaga_hn_\(tgl\|hit\)  (eaga_hn_\(tgl\|hit\)      ),$/d
/^wire \[1:0\]   eaga_nt_hit; /d
/^wire \[7:6\]   eaga_nt_a;$/d
/^    \.x_tgl(eaga_hn_tgl), \.x_hit(eaga_nt_hit), /d
/^    \.eaga_nt_\(hit\|a\)  *(eaga_nt_\(hit\|a\)   *),$/d
