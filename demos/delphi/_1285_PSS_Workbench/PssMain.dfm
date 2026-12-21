object PssForm: TPssForm
  Left = 0
  Top = 0
  Caption = #36827#38144#23384#24037#20316#21488
  ClientHeight = 720
  ClientWidth = 1020
  Color = clBtnFace
  Constraints.MinHeight = 700
  Constraints.MinWidth = 1028
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnResize = FormResize
  TextHeight = 21
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 110
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 2
    object lblTitle: TLabel
      Left = 24
      Top = 12
      Width = 200
      Height = 34
      Caption = #36827#38144#23384#24037#20316#21488
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210688
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Left = 24
      Top = 54
      Width = 960
      Height = 22
      AutoSize = False
      Caption = #36827#36135#12289#21334#36135#12289#24211#23384#12289#27424#27454#22235#26412#36134#65292#20219#20309#19968#26412#23545#19981#19978#65292#26376#24213#23601#24471#36890#23477#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Left = 24
      Top = 80
      Width = 980
      Height = 22
      AutoSize = False
      Caption = #24590#20040#29992#65306#9312' '#24314#36134#31034#20363#12288#9313' '#22635#21830#21697#26723#26696#12288#9314' '#37319#36141#20837#24211#12288#9315' '#38144#21806#20986#24211#12288#9316' '#24211#23384#25253#34920#65288#20914#32418' / '#23548#20986' CSV'#65289
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlTabs: TPanel
    Left = 0
    Top = 110
    Width = 1020
    Height = 44
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    object btnSeed: TButton
      Left = 24
      Top = 4
      Width = 150
      Height = 34
      Caption = #9312' '#24314#36134#31034#20363
      TabOrder = 0
      OnClick = On_Seed
    end
    object btnTabItem: TButton
      Left = 182
      Top = 4
      Width = 150
      Height = 34
      Caption = #9313' '#21830#21697#26723#26696
      TabOrder = 1
      OnClick = On_Tab_Item
    end
    object btnTabIn: TButton
      Left = 340
      Top = 4
      Width = 150
      Height = 34
      Caption = #9314' '#37319#36141#20837#24211
      TabOrder = 2
      OnClick = On_Tab_In
    end
    object btnTabOut: TButton
      Left = 498
      Top = 4
      Width = 150
      Height = 34
      Caption = #9315' '#38144#21806#20986#24211
      TabOrder = 3
      OnClick = On_Tab_Out
    end
    object btnTabReport: TButton
      Left = 656
      Top = 4
      Width = 160
      Height = 34
      Caption = #9316' '#24211#23384#25253#34920
      TabOrder = 4
      OnClick = On_Tab_Report
    end
  end
  object pc: TPageControl
    Left = 6
    Top = 154
    Width = 1008
    Height = 536
    ActivePage = tsItems
    Align = alClient
    TabOrder = 0
    object tsItems: TTabSheet
      Caption = #21830#21697#26723#26696
      object pnlEdit: TPanel
        Left = 672
        Top = 0
        Width = 328
        Height = 506
        Align = alRight
        BevelOuter = bvNone
        Color = 15328744
        ParentBackground = False
        TabOrder = 0
        object lblEditHead: TLabel
          Left = 14
          Top = 10
          Width = 130
          Height = 26
          Caption = #21830#21697#26723#26696
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 4210688
          Font.Height = -18
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = [fsBold]
          ParentFont = False
        end
        object lblCodeEdit: TLabel
          Left = 14
          Top = 46
          Width = 40
          Height = 21
          Caption = #32534#30721
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object lblNameEdit: TLabel
          Left = 176
          Top = 46
          Width = 40
          Height = 21
          Caption = #21517#31216
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object lblUnitEdit: TLabel
          Left = 14
          Top = 110
          Width = 40
          Height = 21
          Caption = #21333#20301
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object lblPriceEdit: TLabel
          Left = 126
          Top = 110
          Width = 40
          Height = 21
          Caption = #21806#20215
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object lblLowEdit: TLabel
          Left = 228
          Top = 110
          Width = 80
          Height = 21
          Caption = #23433#20840#24211#23384
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
        end
        object btnSaveItem: TButton
          Left = 14
          Top = 188
          Width = 148
          Height = 40
          Caption = #20445#23384#21830#21697
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 0
          OnClick = On_Save_Item
        end
        object btnClearItem: TButton
          Left = 170
          Top = 188
          Width = 144
          Height = 40
          Caption = #28165#31354#34920#21333
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 1
          OnClick = On_Clear_Item
        end
        object lblItemMsg: TLabel
          Left = 14
          Top = 244
          Width = 300
          Height = 150
          AutoSize = False
          Caption = #28857#24038#36793#20219#24847#19968#34892#65292#25226#21830#21697#35835#36827#34920#21333#20877#25913#12290#32534#30721#21807#19968#65292#25913#19981#21160#23601#25442#19968#20010#32534#30721#12290#24211#23384#19982#22343#20215#30001#20837#24211#33258#21160#31639#65292#19981#33021#25163#22635#12290
          Font.Charset = DEFAULT_CHARSET
          Font.Color = 8421504
          Font.Height = -14
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          WordWrap = True
        end
        object edtCode: TEdit
          Left = 14
          Top = 68
          Width = 150
          Height = 30
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 2
        end
        object edtName: TEdit
          Left = 176
          Top = 68
          Width = 138
          Height = 30
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 3
        end
        object edtUnit: TEdit
          Left = 14
          Top = 132
          Width = 100
          Height = 30
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 4
        end
        object edtSalePrice: TEdit
          Left = 126
          Top = 132
          Width = 90
          Height = 30
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 5
        end
        object edtLow: TEdit
          Left = 228
          Top = 132
          Width = 86
          Height = 30
          Font.Charset = DEFAULT_CHARSET
          Font.Color = clWindowText
          Font.Height = -16
          Font.Name = 'Microsoft YaHei UI'
          Font.Style = []
          ParentFont = False
          TabOrder = 6
        end
      end
      object sgItems: TStringGrid
        Left = 0
        Top = 0
        Width = 672
        Height = 506
        Align = alClient
        ColCount = 8
        ColWidths = (
          78
          166
          56
          76
          76
          76
          56
          46)
        DefaultRowHeight = 26
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing, goRowSelect]
        ParentFont = False
        TabOrder = 1
        OnSelectCell = On_Pick_Item
      end
    end
    object tsIn: TTabSheet
      Caption = #37319#36141#20837#24211
      ImageIndex = 1
      object lblSupp: TLabel
        Left = 16
        Top = 12
        Width = 60
        Height = 21
        Caption = #20379#24212#21830
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblDay: TLabel
        Left = 292
        Top = 12
        Width = 40
        Height = 21
        Caption = #26085#26399
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblNote: TLabel
        Left = 428
        Top = 12
        Width = 40
        Height = 21
        Caption = #22791#27880
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblPick: TLabel
        Left = 16
        Top = 76
        Width = 40
        Height = 21
        Caption = #21830#21697
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblQty: TLabel
        Left = 348
        Top = 76
        Width = 40
        Height = 21
        Caption = #25968#37327
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblLinePrice: TLabel
        Left = 440
        Top = 76
        Width = 60
        Height = 21
        Caption = #36827#20215
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblDraft: TLabel
        Left = 16
        Top = 452
        Width = 400
        Height = 26
        Caption = #26412#27425#21512#35745' 0.00 '#20803
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210688
        Font.Height = -18
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object btnAddLine: TButton
        Left = 552
        Top = 94
        Width = 130
        Height = 32
        Caption = #21152#20837#26126#32454
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 0
        OnClick = On_Add_In
      end
      object btnPost: TButton
        Left = 692
        Top = 142
        Width = 290
        Height = 46
        Caption = #36807#36134#20837#24211
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
        TabOrder = 1
        OnClick = On_Post_In
      end
      object btnDrop: TButton
        Left = 692
        Top = 196
        Width = 290
        Height = 34
        Caption = #28165#31354#26126#32454
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 2
        OnClick = On_Drop_In
      end
      object cbSupp: TComboBox
        Left = 16
        Top = 34
        Width = 260
        Height = 30
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 3
      end
      object edtDay: TEdit
        Left = 292
        Top = 34
        Width = 120
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 4
      end
      object edtNote: TEdit
        Left = 428
        Top = 34
        Width = 280
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 5
      end
      object cbItem: TComboBox
        Left = 16
        Top = 98
        Width = 320
        Height = 30
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 6
      end
      object edtQty: TEdit
        Left = 348
        Top = 98
        Width = 80
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 7
      end
      object edtPrice: TEdit
        Left = 440
        Top = 98
        Width = 100
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 8
      end
      object sgLines: TStringGrid
        Left = 16
        Top = 142
        Width = 666
        Height = 300
        ColCount = 4
        ColWidths = (
          300
          90
          110
          160)
        DefaultRowHeight = 26
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        ParentFont = False
        TabOrder = 9
      end
      object mmoMsg: TMemo
        Left = 692
        Top = 240
        Width = 290
        Height = 200
        BorderStyle = bsNone
        Color = 15790320
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210752
        Font.Height = -14
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 10
        WordWrap = True
      end
    end
    object tsOut: TTabSheet
      Caption = #38144#21806#20986#24211
      ImageIndex = 2
      object lblCust: TLabel
        Left = 16
        Top = 12
        Width = 40
        Height = 21
        Caption = #23458#25143
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblDay2: TLabel
        Left = 292
        Top = 12
        Width = 40
        Height = 21
        Caption = #26085#26399
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblNote2: TLabel
        Left = 428
        Top = 12
        Width = 40
        Height = 21
        Caption = #22791#27880
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblPick2: TLabel
        Left = 16
        Top = 76
        Width = 40
        Height = 21
        Caption = #21830#21697
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblQty2: TLabel
        Left = 348
        Top = 76
        Width = 40
        Height = 21
        Caption = #25968#37327
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblLinePrice2: TLabel
        Left = 440
        Top = 76
        Width = 60
        Height = 21
        Caption = #21806#20215
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblDraft2: TLabel
        Left = 16
        Top = 452
        Width = 400
        Height = 26
        Caption = #26412#27425#21512#35745' 0.00 '#20803
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210688
        Font.Height = -18
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
      end
      object btnAddLine2: TButton
        Left = 552
        Top = 94
        Width = 130
        Height = 32
        Caption = #21152#20837#26126#32454
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 0
        OnClick = On_Add_Out
      end
      object btnPost2: TButton
        Left = 692
        Top = 142
        Width = 290
        Height = 46
        Caption = #36807#36134#20986#24211
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
        TabOrder = 1
        OnClick = On_Post_Out
      end
      object btnDrop2: TButton
        Left = 692
        Top = 196
        Width = 290
        Height = 34
        Caption = #28165#31354#26126#32454
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 2
        OnClick = On_Drop_Out
      end
      object cbCust: TComboBox
        Left = 16
        Top = 34
        Width = 260
        Height = 30
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 3
      end
      object edtDay2: TEdit
        Left = 292
        Top = 34
        Width = 120
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 4
      end
      object edtNote2: TEdit
        Left = 428
        Top = 34
        Width = 280
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 5
      end
      object cbItem2: TComboBox
        Left = 16
        Top = 98
        Width = 320
        Height = 30
        Style = csDropDownList
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 6
      end
      object edtQty2: TEdit
        Left = 348
        Top = 98
        Width = 80
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 7
      end
      object edtPrice2: TEdit
        Left = 440
        Top = 98
        Width = 100
        Height = 30
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 8
      end
      object sgLines2: TStringGrid
        Left = 16
        Top = 142
        Width = 666
        Height = 300
        ColCount = 4
        ColWidths = (
          300
          90
          110
          160)
        DefaultRowHeight = 26
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        ParentFont = False
        TabOrder = 9
      end
      object mmoMsg2: TMemo
        Left = 692
        Top = 240
        Width = 290
        Height = 200
        BorderStyle = bsNone
        Color = 15790320
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210752
        Font.Height = -14
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssVertical
        TabOrder = 10
        WordWrap = True
      end
    end
    object tsReport: TTabSheet
      Caption = #24211#23384#25253#34920
      ImageIndex = 3
      object lblSum: TLabel
        Left = 16
        Top = 10
        Width = 640
        Height = 72
        AutoSize = False
        Caption = #24211#23384#24635#39069' 0.00 '#20803' '#183' '#21697#31181' 0 '#183' '#20302#24211#23384' 0'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 4210688
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = [fsBold]
        ParentFont = False
        WordWrap = True
      end
      object lblDocHead: TLabel
        Left = 16
        Top = 308
        Width = 400
        Height = 21
        Caption = #26368#36817#21333#25454#65288#36873#20013#19968#34892#21487#20914#32418#65289
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
      end
      object lblExportMsg: TLabel
        Left = 676
        Top = 428
        Width = 300
        Height = 70
        AutoSize = False
        Caption = #23548#20986#25991#20214#20889#22312' exe '#21516#30446#24405#65306#24211#23384#19968#24352#12289#21333#25454#19968#24352#65292'UTF-8 '#24102' BOM'#65292'Excel '#30452#25509#25171#24320#12290
        Font.Charset = DEFAULT_CHARSET
        Font.Color = 8421504
        Font.Height = -14
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        WordWrap = True
      end
      object sgStock: TStringGrid
        Left = 16
        Top = 84
        Width = 640
        Height = 208
        ColCount = 7
        ColWidths = (
          80
          170
          56
          80
          80
          90
          56)
        DefaultRowHeight = 26
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        ParentFont = False
        TabOrder = 0
      end
      object sgDocs: TStringGrid
        Left = 16
        Top = 332
        Width = 640
        Height = 150
        ColCount = 6
        ColWidths = (
          104
          56
          140
          96
          110
          104)
        DefaultRowHeight = 26
        FixedCols = 0
        RowCount = 2
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect]
        ParentFont = False
        TabOrder = 1
        OnSelectCell = On_Pick_Doc
      end
      object btnReverse: TButton
        Left = 676
        Top = 332
        Width = 300
        Height = 40
        Caption = #20914#32418#36873#20013#21333#25454
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 2
        OnClick = On_Reverse
      end
      object btnExport: TButton
        Left = 676
        Top = 380
        Width = 300
        Height = 40
        Caption = #23548#20986#24211#23384#19982#21333#25454' CSV'
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -16
        Font.Name = 'Microsoft YaHei UI'
        Font.Style = []
        ParentFont = False
        TabOrder = 3
        OnClick = On_Export
      end
    end
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 690
    Width = 1020
    Height = 30
    Panels = <>
    SimplePanel = True
  end
end
