object Rep_Form: TRep_Form
  Left = 0
  Top = 0
  Caption = #25253#34920
  ClientHeight = 680
  ClientWidth = 1120
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1120
    Height = 62
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 16
      Width = 140
      Height = 24
      Caption = #25253#34920
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblFrom: TLabel
      Left = 150
      Top = 20
      Width = 40
      Height = 17
      Caption = #26085#26399#20174
    end
    object lblTo: TLabel
      Left = 322
      Top = 20
      Width = 20
      Height = 17
      Caption = #21040
    end
    object edFrom: TEdit
      Left = 194
      Top = 16
      Width = 116
      Height = 25
      TabOrder = 0
    end
    object edTo: TEdit
      Left = 346
      Top = 16
      Width = 116
      Height = 25
      TabOrder = 1
    end
    object btnRun: TButton
      Left = 478
      Top = 14
      Width = 96
      Height = 30
      Caption = #37325#26032#35745#31639
      TabOrder = 2
      OnClick = btnRunClick
    end
    object btnExport: TButton
      Left = 906
      Top = 14
      Width = 96
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #23548#20986' CSV'
      TabOrder = 3
      OnClick = btnExportClick
    end
    object btnClose: TButton
      Left = 1010
      Top = 14
      Width = 96
      Height = 30
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 4
      OnClick = btnCloseClick
    end
  end
  object lblStatus: TLabel
    Left = 0
    Top = 644
    Width = 1120
    Height = 36
    Align = alBottom
    AutoSize = False
    Caption = #29366#24577
    Font.Charset = GB2312_CHARSET
    Font.Color = 6316128
    Font.Height = -12
    Font.Name = #24494#36719#38597#40657
    Font.Style = []
    ParentFont = False
    Layout = tlCenter
    WordWrap = True
  end
  object pc: TPageControl
    Left = 0
    Top = 62
    Width = 1120
    Height = 582
    ActivePage = tabStock
    Align = alClient
    TabOrder = 2
    OnChange = pcChange
    object tabStock: TTabSheet
      Caption = #24211#23384#20313#39069
      object sgStock: TStringGrid
        Left = 0
        Top = 0
        Width = 1112
        Height = 554
        Align = alClient
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          160
          110
          300
          140
          90
          110
          140)
      end
    end
    object tabLedger: TTabSheet
      Caption = #20986#20837#24211#21488#36134
      object sgLedger: TStringGrid
        Left = 0
        Top = 0
        Width = 1112
        Height = 554
        Align = alClient
        ColCount = 10
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          100
          130
          70
          260
          120
          80
          80
          100
          110
          150)
      end
    end
    object tabSales: TTabSheet
      Caption = #38144#21806#27719#24635
      object sgSales: TStringGrid
        Left = 0
        Top = 0
        Width = 1112
        Height = 554
        Align = alClient
        ColCount = 7
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          110
          300
          110
          120
          120
          120
          90)
      end
    end
    object tabCash: TTabSheet
      Caption = #25910#38134#26085#25253
      object sgCash: TStringGrid
        Left = 0
        Top = 0
        Width = 1112
        Height = 554
        Align = alClient
        ColCount = 9
        DefaultRowHeight = 24
        FixedCols = 0
        RowCount = 2
        Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
        TabOrder = 0
        ColWidths = (
          110
          70
          120
          110
          120
          120
          110
          110
          120)
      end
    end
  end
end
