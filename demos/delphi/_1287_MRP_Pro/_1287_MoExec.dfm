object MoExec_Form: TMoExec_Form
  Left = 0
  Top = 0
  Caption = #29983#20135#35746#21333#25191#34892#21488
  ClientHeight = 720
  ClientWidth = 1150
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1150
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 220
      Height = 28
      Caption = #29983#20135#35746#21333#25191#34892#21488
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 1110
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#36710#38388#19982#20179#24211#30340#26085#24120#25805#20316#21488#12290#39046#26009' '#8594' '#25253#24037' '#8594' '#20837#24211' '#8594' '#20851#21333#65292#27599#19968#27493#37117#20889#20837#21333#25454#24182#21487#36861#28335#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 690
    Width = 1150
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
      Width = 1150
      Height = 30
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 5
      Margins.Right = 12
      Margins.Bottom = 5
      AutoSize = False
      Caption = #23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pnlList: TPanel
    Left = 0
    Top = 64
    Width = 430
    Height = 626
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 2
    object lblListCap: TLabel
      Left = 12
      Top = 12
      Width = 406
      Height = 24
      Align = alTop
      Caption = #29983#20135#35746#21333
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgOrders: TStringGrid
      Left = 12
      Top = 36
      Width = 406
      Height = 578
      Align = alClient
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgOrdersSelectCell
      ColWidths = (
          108
          96
          44
          44)
    end
  end
  object pnlRight: TPanel
    Left = 430
    Top = 64
    Width = 720
    Height = 626
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 10
    TabOrder = 3
    object pnlInfo: TPanel
      Left = 10
      Top = 10
      Width = 700
      Height = 150
      Align = alTop
      BevelOuter = bvNone
      Color = 16448250
      ParentBackground = False
      ParentColor = False
      TabOrder = 0
      object lblNoCap: TLabel
        Left = 12
        Top = 6
        Width = 40
        Height = 17
        Caption = #21333#21495
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblNo: TLabel
        Left = 12
        Top = 24
        Width = 130
        Height = 20
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblMatCap: TLabel
        Left = 150
        Top = 6
        Width = 40
        Height = 17
        Caption = #29289#26009
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblMat: TLabel
        Left = 150
        Top = 24
        Width = 220
        Height = 20
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblQtyCap: TLabel
        Left = 380
        Top = 6
        Width = 60
        Height = 17
        Caption = #35745#21010#25968#37327
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblQty: TLabel
        Left = 380
        Top = 24
        Width = 70
        Height = 20
        Caption = '0'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblDoneCap: TLabel
        Left = 462
        Top = 6
        Width = 50
        Height = 17
        Caption = #24050#20837#24211
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblDone: TLabel
        Left = 462
        Top = 24
        Width = 60
        Height = 20
        Caption = '0'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblScrapCap: TLabel
        Left = 534
        Top = 6
        Width = 30
        Height = 17
        Caption = #25253#24223
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblScrap: TLabel
        Left = 534
        Top = 24
        Width = 50
        Height = 20
        Caption = '0'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblStCap: TLabel
        Left = 596
        Top = 6
        Width = 30
        Height = 17
        Caption = #29366#24577
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblSt: TLabel
        Left = 596
        Top = 24
        Width = 90
        Height = 20
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 2050766
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblMatCostCap: TLabel
        Left = 12
        Top = 46
        Width = 60
        Height = 17
        Caption = #26448#26009#25104#26412
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblMatCost: TLabel
        Left = 80
        Top = 44
        Width = 90
        Height = 20
        Caption = '0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblOpCostCap: TLabel
        Left = 190
        Top = 46
        Width = 60
        Height = 17
        Caption = #20154#24037#25104#26412
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblOpCost: TLabel
        Left = 258
        Top = 44
        Width = 90
        Height = 20
        Caption = '0.00'
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblUnitCap: TLabel
        Left = 368
        Top = 46
        Width = 80
        Height = 17
        Caption = #20837#24211#21333#20301#25104#26412
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblUnit: TLabel
        Left = 456
        Top = 44
        Width = 90
        Height = 20
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 2050766
        Font.Height = -14
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblOpCap: TLabel
        Left = 12
        Top = 72
        Width = 30
        Height = 17
        Caption = #24037#24207
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblOkCap: TLabel
        Left = 228
        Top = 72
        Width = 30
        Height = 17
        Caption = #21512#26684
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblNgCap: TLabel
        Left = 298
        Top = 72
        Width = 30
        Height = 17
        Caption = #19981#33391
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblMinCap: TLabel
        Left = 368
        Top = 72
        Width = 60
        Height = 17
        Caption = #24037#26102'('#20998')'
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblUserCap: TLabel
        Left = 452
        Top = 72
        Width = 60
        Height = 17
        Caption = #25805#20316#21592
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblRecvCap: TLabel
        Left = 568
        Top = 72
        Width = 60
        Height = 17
        Caption = #20837#24211#25968#37327
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object cbOp: TComboBox
        Left = 12
        Top = 90
        Width = 206
        Height = 25
        Style = csDropDownList
        TabOrder = 0
      end
      object edOk: TEdit
        Left = 228
        Top = 90
        Width = 60
        Height = 25
        TabOrder = 1
      end
      object edNg: TEdit
        Left = 298
        Top = 90
        Width = 60
        Height = 25
        TabOrder = 2
      end
      object edMin: TEdit
        Left = 368
        Top = 90
        Width = 74
        Height = 25
        TabOrder = 3
      end
      object edUser: TEdit
        Left = 452
        Top = 90
        Width = 106
        Height = 25
        TabOrder = 4
      end
      object edRecv: TEdit
        Left = 568
        Top = 90
        Width = 74
        Height = 25
        TabOrder = 5
      end
      object btnIssue: TButton
        Left = 12
        Top = 122
        Width = 120
        Height = 24
        Caption = #39046#26009#65288#25972#21333#65289
        Font.Charset = GB2312_CHARSET
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        TabOrder = 6
        OnClick = btnIssueClick
      end
      object btnReport: TButton
        Left = 142
        Top = 122
        Width = 120
        Height = 24
        Caption = #25253#24037
        Font.Charset = GB2312_CHARSET
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        TabOrder = 7
        OnClick = btnReportClick
      end
      object btnReceive: TButton
        Left = 272
        Top = 122
        Width = 120
        Height = 24
        Caption = #23436#24037#20837#24211
        Font.Charset = GB2312_CHARSET
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        TabOrder = 8
        OnClick = btnReceiveClick
      end
      object btnClose: TButton
        Left = 402
        Top = 122
        Width = 120
        Height = 24
        Caption = #20851#21333#32467#28165
        Font.Charset = GB2312_CHARSET
        Font.Color = 6316128
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
        TabOrder = 9
        OnClick = btnCloseClick
      end
    end
    object lblCompCap: TLabel
      Left = 10
      Top = 160
      Width = 700
      Height = 22
      Align = alTop
      Caption = #29992#26009#26126#32454#65288#38656#27714' / '#24050#39046' / '#24211#23384#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgComp: TStringGrid
      Left = 10
      Top = 182
      Width = 700
      Height = 170
      Align = alTop
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 2
      ColWidths = (
        90
        150
        80
        80
        80
        90
        90)
    end
    object lblOpsCap: TLabel
      Left = 10
      Top = 352
      Width = 700
      Height = 22
      Align = alTop
      Caption = #24037#24207#36827#24230#65288#35745#21010' / '#23454#38469' / '#21512#26684' / '#19981#33391#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgOps: TStringGrid
      Left = 10
      Top = 374
      Width = 700
      Height = 242
      Align = alClient
      ColCount = 8
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 3
      ColWidths = (
        60
        140
        90
        80
        80
        70
        70
        70)
    end
  end
end
