object Pos_Form: TPos_Form
  Left = 0
  Top = 0
  Caption = #25910#38134#21488
  ClientHeight = 760
  ClientWidth = 1180
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnKeyDown = FormKeyDown
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1180
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 16
      Width = 80
      Height = 24
      Caption = #25910#38134#21488
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblScan: TLabel
      Left = 130
      Top = 22
      Width = 60
      Height = 17
      Caption = #26465#30721'/'#32534#30721
    end
    object lblQty: TLabel
      Left = 404
      Top = 22
      Width = 30
      Height = 17
      Caption = #25968#37327
    end
    object lblHint: TLabel
      Left = 690
      Top = 14
      Width = 470
      Height = 36
      AutoSize = False
      Caption = #25195#30721#25110#36755#32534#30721#21518#22238#36710#21152#20837#36141#29289#36710#65307#20250#21592#20808#21047#20250#21592#21345#65307'F9 '#32467#31639#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object edScan: TEdit
      Left = 196
      Top = 18
      Width = 200
      Height = 26
      TabOrder = 0
      TextHint = #26465#30721#25110#21830#21697#32534#30721
      OnKeyDown = edScanKeyDown
    end
    object edQty: TEdit
      Left = 440
      Top = 18
      Width = 60
      Height = 26
      TabOrder = 1
      Text = '1'
    end
    object btnAdd: TButton
      Left = 512
      Top = 17
      Width = 120
      Height = 28
      Caption = #21152#20837#65288#22238#36710#65289
      TabOrder = 2
      OnClick = btnAddClick
    end
  end
  object pnlStatus: TPanel
    Left = 0
    Top = 730
    Width = 1180
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1180
      Height = 30
      Align = alClient
      AutoSize = False
      Caption = '  '#23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pnlBody: TPanel
    Left = 0
    Top = 64
    Width = 1180
    Height = 666
    Align = alClient
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object pnlRight: TPanel
      Left = 810
      Top = 0
      Width = 370
      Height = 666
      Align = alRight
      BevelOuter = bvNone
      Color = 16448250
      ParentBackground = False
      ParentColor = False
      TabOrder = 2
      object lblCardCap: TLabel
        Left = 16
        Top = 14
        Width = 60
        Height = 17
        Caption = #20250#21592#21345
      end
      object lblMember: TLabel
        Left = 16
        Top = 42
        Width = 338
        Height = 34
        AutoSize = False
        Caption = #25955#23458#65288#26410#21047#20250#21592#21345#65289
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        WordWrap = True
      end
      object lblPayCap: TLabel
        Left = 16
        Top = 96
        Width = 40
        Height = 17
        Caption = #24212#25910
      end
      object lblPay: TLabel
        Left = 66
        Top = 82
        Width = 288
        Height = 40
        AutoSize = False
        Caption = '0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -28
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblSub: TLabel
        Left = 16
        Top = 126
        Width = 338
        Height = 18
        Caption = #23567#35745' 0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblOff: TLabel
        Left = 16
        Top = 148
        Width = 338
        Height = 18
        Caption = #25972#21333#20248#24800' -0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblTenderCap: TLabel
        Left = 16
        Top = 176
        Width = 60
        Height = 17
        Caption = #20184#27454#26041#24335
      end
      object lblAmtCap: TLabel
        Left = 210
        Top = 176
        Width = 30
        Height = 17
        Caption = #37329#39069
      end
      object lblChangeCap: TLabel
        Left = 16
        Top = 312
        Width = 40
        Height = 17
        Caption = #25214#38646
      end
      object lblChange: TLabel
        Left = 66
        Top = 306
        Width = 288
        Height = 26
        AutoSize = False
        Caption = '0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -16
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblShift: TLabel
        Left = 16
        Top = 550
        Width = 338
        Height = 34
        AutoSize = False
        Caption = #29677#27425#65306#26410#24320#29677
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        WordWrap = True
      end
      object lblFloatCap: TLabel
        Left = 16
        Top = 592
        Width = 50
        Height = 17
        Caption = #22791#29992#37329
      end
      object lblCashCap: TLabel
        Left = 16
        Top = 622
        Width = 50
        Height = 17
        Caption = #28857#38046
      end
      object edCard: TEdit
        Left = 76
        Top = 10
        Width = 170
        Height = 26
        TabOrder = 0
        TextHint = #21047#20250#21592#21345#25110#36755#21345#21495
        OnKeyDown = edCardKeyDown
      end
      object btnWalkin: TButton
        Left = 254
        Top = 9
        Width = 100
        Height = 28
        Caption = #25913#25955#23458
        TabOrder = 1
        OnClick = btnWalkinClick
      end
      object cbMethod: TComboBox
        Left = 84
        Top = 172
        Width = 116
        Height = 25
        Style = csDropDownList
        TabOrder = 2
      end
      object edAmount: TEdit
        Left = 246
        Top = 172
        Width = 66
        Height = 26
        TabOrder = 3
        OnKeyDown = edAmountKeyDown
      end
      object btnAddPay: TButton
        Left = 318
        Top = 170
        Width = 36
        Height = 28
        Caption = #35760
        TabOrder = 4
        OnClick = btnAddPayClick
      end
      object sgPays: TStringGrid
        Left = 16
        Top = 202
        Width = 338
        Height = 96
        ColCount = 3
        DefaultRowHeight = 22
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 5
        ColWidths = (
          110
          110
          110)
      end
      object btnPay: TButton
        Left = 16
        Top = 334
        Width = 160
        Height = 40
        Caption = #32467#31639' F9'
        Font.Charset = GB2312_CHARSET
        Font.Color = clWindowText
        Font.Height = -15
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
        TabOrder = 6
        OnClick = btnPayClick
      end
      object btnQuick: TButton
        Left = 186
        Top = 334
        Width = 168
        Height = 40
        Caption = #29616#37329#19968#27425#20184#28165
        TabOrder = 7
        OnClick = btnQuickClick
      end
      object btnPark: TButton
        Left = 16
        Top = 380
        Width = 160
        Height = 30
        Caption = #25346#21333
        TabOrder = 8
        OnClick = btnParkClick
      end
      object btnVoid: TButton
        Left = 186
        Top = 380
        Width = 168
        Height = 30
        Caption = #36864#36135#65288#25353#21333#21495#65289
        TabOrder = 9
        OnClick = btnVoidClick
      end
      object edVoidNo: TEdit
        Left = 16
        Top = 416
        Width = 338
        Height = 26
        TabOrder = 10
        TextHint = #36864#36135#21333#21495#65306#22635#21407#23567#31080#21495#20877#28857#19978#38754#30340#12300#36864#36135#12301
      end
      object memoReceipt: TMemo
        Left = 16
        Top = 450
        Width = 338
        Height = 92
        Font.Charset = GB2312_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 11
      end
      object edFloat: TEdit
        Left = 74
        Top = 588
        Width = 70
        Height = 26
        TabOrder = 12
        Text = '0'
      end
      object btnOpenShift: TButton
        Left = 154
        Top = 586
        Width = 70
        Height = 28
        Caption = #24320#29677
        TabOrder = 13
        OnClick = btnOpenShiftClick
      end
      object edCash: TEdit
        Left = 74
        Top = 618
        Width = 70
        Height = 26
        TabOrder = 14
        Text = '0'
      end
      object btnCloseShift: TButton
        Left = 154
        Top = 616
        Width = 200
        Height = 28
        Caption = #20132#29677#24182#26680#23545#38065#31665
        TabOrder = 15
        OnClick = btnCloseShiftClick
      end
    end
    object pnlLeft: TPanel
      Left = 0
      Top = 0
      Width = 810
      Height = 500
      Align = alClient
      BevelOuter = bvNone
      TabOrder = 0
      object pnlCartTop: TPanel
        Left = 0
        Top = 64
        Width = 810
        Height = 46
        Align = alTop
        BevelOuter = bvNone
        Color = 16448250
        ParentBackground = False
        ParentColor = False
        TabOrder = 3
        object btnPlus: TButton
          Left = 12
          Top = 9
          Width = 90
          Height = 28
          Caption = #25968#37327' +1'
          TabOrder = 0
          OnClick = btnPlusClick
        end
        object btnMinus: TButton
          Left = 108
          Top = 9
          Width = 90
          Height = 28
          Caption = #25968#37327' -1'
          TabOrder = 1
          OnClick = btnMinusClick
        end
        object edSetQty: TEdit
          Left = 212
          Top = 10
          Width = 66
          Height = 26
          TabOrder = 2
          TextHint = #26032#25968#37327
        end
        object btnSetQty: TButton
          Left = 284
          Top = 9
          Width = 72
          Height = 28
          Caption = #25913#20026
          TabOrder = 3
          OnClick = btnSetQtyClick
        end
        object btnDelRow: TButton
          Left = 366
          Top = 9
          Width = 90
          Height = 28
          Caption = #21024#38500#34892
          TabOrder = 4
          OnClick = btnDelRowClick
        end
        object btnClear: TButton
          Left = 462
          Top = 9
          Width = 90
          Height = 28
          Caption = #28165#31354
          TabOrder = 5
          OnClick = btnClearClick
        end
      end
      object pnlParked: TPanel
        Left = 0
        Top = 516
        Width = 810
        Height = 150
        Align = alBottom
        BevelOuter = bvNone
        Color = 16448250
        ParentBackground = False
        ParentColor = False
        TabOrder = 4
        object lblParkCap: TLabel
          Left = 14
          Top = 6
          Width = 240
          Height = 18
          Caption = #25346#21333#21306#65288'0 '#21333#31561#24453#21462#22238#65289
          Font.Charset = GB2312_CHARSET
          Font.Color = 3815994
          Font.Height = -12
          Font.Name = #24494#36719#38597#40657
          Font.Style = []
          ParentFont = False
        end
        object sgParks: TStringGrid
          Left = 14
          Top = 28
          Width = 630
          Height = 112
          ColCount = 3
          DefaultRowHeight = 22
          FixedCols = 0
          RowCount = 2
          Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
          TabOrder = 0
          ColWidths = (
            200
            200
            200)
        end
        object btnTake: TButton
          Left = 656
          Top = 28
          Width = 130
          Height = 30
          Caption = #21462#21333
          TabOrder = 1
          OnClick = btnTakeClick
        end
        object btnDropPark: TButton
          Left = 656
          Top = 66
          Width = 130
          Height = 30
          Caption = #20316#24223#25346#21333
          TabOrder = 2
          OnClick = btnDropParkClick
        end
      end
      object pnlCart: TPanel
        Left = 0
        Top = 46
        Width = 810
        Height = 470
        Align = alClient
        BevelOuter = bvNone
        TabOrder = 5
        object sgCart: TStringGrid
          Left = 0
          Top = 0
          Width = 810
          Height = 470
          Align = alClient
          ColCount = 6
          DefaultRowHeight = 24
          FixedCols = 0
          RowCount = 2
          Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
          TabOrder = 0
          OnSelectCell = sgCartSelectCell
          ColWidths = (
            50
            220
            140
            70
            80
            160)
        end
      end
    end
  end
end
