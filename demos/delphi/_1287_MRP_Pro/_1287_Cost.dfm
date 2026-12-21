object Cost_Form: TCost_Form
  Left = 0
  Top = 0
  Caption = #25104#26412#26680#31639#21488
  ClientHeight = 700
  ClientWidth = 1100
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
    Width = 1100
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
      Width = 160
      Height = 28
      Caption = #25104#26412#26680#31639#21488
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
      Width = 1060
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#23545#27604#35746#21333#30340#35745#21010#25104#26412#19982#23454#38469#25104#26412#12290#23454#38469#26448#26009#26469#33258#39046#26009#37329#39069#65292#23454#38469#20154#24037#26469#33258#25253#24037#24037#26102' '#215' '#24037#20316#20013#24515#36153#29575#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlBar: TPanel
    Left = 0
    Top = 624
    Width = 1100
    Height = 46
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object btnRefresh: TButton
      Left = 12
      Top = 6
      Width = 110
      Height = 34
      Caption = #21047#26032
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = btnRefreshClick
    end
    object btnRoll: TButton
      Left = 132
      Top = 6
      Width = 160
      Height = 34
      Caption = #37325#31639#26631#20934#25104#26412
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = btnRollClick
    end
    object btnExport: TButton
      Left = 302
      Top = 6
      Width = 160
      Height = 34
      Caption = #23548#20986#35746#21333#25104#26412' CSV'
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = btnExportClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 670
    Width = 1100
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1100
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
    Width = 360
    Height = 560
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblListCap: TLabel
      Left = 12
      Top = 12
      Width = 336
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
      Width = 336
      Height = 512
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
    Left = 360
    Top = 64
    Width = 740
    Height = 560
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 10
    TabOrder = 4
    object pnlKpi: TPanel
      Left = 10
      Top = 10
      Width = 720
      Height = 118
      Align = alTop
      BevelOuter = bvNone
      Color = 16448250
      ParentBackground = False
      ParentColor = False
      TabOrder = 0
      object lblPlanCap: TLabel
        Left = 14
        Top = 10
        Width = 60
        Height = 17
        Caption = #35745#21010#25104#26412
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblPlan: TLabel
        Left = 14
        Top = 30
        Width = 200
        Height = 26
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -18
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblActMatCap: TLabel
        Left = 240
        Top = 10
        Width = 60
        Height = 17
        Caption = #23454#38469#26448#26009
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblActMat: TLabel
        Left = 240
        Top = 30
        Width = 200
        Height = 26
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -18
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblActOpCap: TLabel
        Left = 466
        Top = 10
        Width = 60
        Height = 17
        Caption = #23454#38469#20154#24037
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblActOp: TLabel
        Left = 466
        Top = 30
        Width = 200
        Height = 26
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -18
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblActAllCap: TLabel
        Left = 14
        Top = 64
        Width = 60
        Height = 17
        Caption = #23454#38469#21512#35745
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblActAll: TLabel
        Left = 82
        Top = 62
        Width = 200
        Height = 24
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -16
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblUnitCap: TLabel
        Left = 240
        Top = 64
        Width = 60
        Height = 17
        Caption = #21333#20301#25104#26412
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblUnit: TLabel
        Left = 308
        Top = 62
        Width = 240
        Height = 24
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -16
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
      object lblDiffCap: TLabel
        Left = 466
        Top = 64
        Width = 60
        Height = 17
        Caption = #25104#26412#24046#24322
        Font.Charset = GB2312_CHARSET
        Font.Color = 8421504
        Font.Height = -12
        Font.Name = #24494#36719#38597#40657
        Font.Style = []
        ParentFont = False
      end
      object lblDiff: TLabel
        Left = 534
        Top = 62
        Width = 180
        Height = 24
        Caption = #8212
        Font.Charset = GB2312_CHARSET
        Font.Color = 3815994
        Font.Height = -16
        Font.Name = #24494#36719#38597#40657
        Font.Style = [fsBold]
        ParentFont = False
      end
    end
    object lblCompCap: TLabel
      Left = 10
      Top = 128
      Width = 720
      Height = 22
      Align = alTop
      Caption = #26448#26009#26126#32454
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
      Top = 150
      Width = 720
      Height = 170
      Align = alTop
      ColCount = 5
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 1
      ColWidths = (
        200
        80
        80
        90
        100)
    end
    object lblOpsCap: TLabel
      Left = 10
      Top = 320
      Width = 720
      Height = 22
      Align = alTop
      Caption = #24037#24207#25104#26412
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
      Top = 342
      Width = 720
      Height = 208
      Align = alClient
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 2
      ColWidths = (
        180
        100
        90
        90
        90
        100)
    end
  end
end
