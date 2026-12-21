object MoNew_Form: TMoNew_Form
  Left = 0
  Top = 0
  Caption = #29983#20135#35746#21333#24405#20837#21488
  ClientHeight = 700
  ClientWidth = 1080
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
    Width = 1080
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
      Width = 200
      Height = 28
      Caption = #29983#20135#35746#21333#24405#20837#21488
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
      Width = 1040
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#36873#25104#21697#19982#25968#37327' '#8594' '#26597#30475#29992#26009#19982#24037#26102#39044#35272' '#8594' '#8220#24314#31435#35746#21333#8221#29983#25104#33609#31295' '#8594' '#21491#20391#36873#20013#33609#31295#28857#8220#19979#36798#8221#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlForm: TPanel
    Left = 0
    Top = 64
    Width = 1080
    Height = 104
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblMat: TLabel
      Left = 12
      Top = 3
      Width = 40
      Height = 17
      Caption = #25104#21697
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblQty: TLabel
      Left = 274
      Top = 3
      Width = 40
      Height = 17
      Caption = #25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblDay: TLabel
      Left = 366
      Top = 3
      Width = 60
      Height = 17
      Caption = #24320#24037#26085
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblDue: TLabel
      Left = 478
      Top = 3
      Width = 40
      Height = 17
      Caption = #20132#26399
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMemo: TLabel
      Left = 590
      Top = 3
      Width = 40
      Height = 17
      Caption = #22791#27880
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblCostCap: TLabel
      Left = 12
      Top = 64
      Width = 1000
      Height = 20
      AutoSize = False
      Caption = #39044#35745#25104#26412#65306#8212
      Font.Charset = GB2312_CHARSET
      Font.Color = 2050766
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object cbMat: TComboBox
      Left = 12
      Top = 24
      Width = 250
      Height = 25
      Style = csDropDownList
      TabOrder = 0
      OnChange = cbMatChange
    end
    object edQty: TEdit
      Left = 274
      Top = 24
      Width = 80
      Height = 25
      TabOrder = 1
      Text = '1'
      OnChange = edQtyChange
    end
    object edDay: TEdit
      Left = 366
      Top = 24
      Width = 100
      Height = 25
      TabOrder = 2
    end
    object edDue: TEdit
      Left = 478
      Top = 24
      Width = 100
      Height = 25
      TabOrder = 3
    end
    object edMemo: TEdit
      Left = 590
      Top = 24
      Width = 270
      Height = 25
      TabOrder = 4
    end
    object btnCreate: TButton
      Left = 940
      Top = 20
      Width = 124
      Height = 34
      Caption = #24314#31435#35746#21333
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 5
      OnClick = btnCreateClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 670
    Width = 1080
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
      Width = 1080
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
    Left = 680
    Top = 168
    Width = 400
    Height = 502
    Align = alRight
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblListCap: TLabel
      Left = 12
      Top = 12
      Width = 376
      Height = 24
      Align = alTop
      Caption = #24453#19979#36798#33609#31295
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object btnRelease: TButton
      Left = 12
      Top = 452
      Width = 376
      Height = 38
      Align = alBottom
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 8
      Margins.Right = 12
      Margins.Bottom = 12
      Caption = #19979#36798#36873#20013#30340#33609#31295
      Font.Charset = GB2312_CHARSET
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 0
      OnClick = btnReleaseClick
    end
    object sgDraft: TStringGrid
      Left = 12
      Top = 36
      Width = 376
      Height = 416
      Align = alClient
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 1
      OnSelectCell = sgDraftSelectCell
      ColWidths = (
          108
          96
          44
          44)
    end
  end
  object pnlPreview: TPanel
    Left = 0
    Top = 168
    Width = 680
    Height = 502
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 4
    object lblCompCap: TLabel
      Left = 12
      Top = 12
      Width = 656
      Height = 22
      Align = alTop
      Caption = #29992#26009#39044#35272#65288#25353#24403#21069#25968#37327#65292#24211#23384#21482#31639#21407#26009#20179#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object lblOpsCap: TLabel
      Left = 12
      Top = 210
      Width = 656
      Height = 22
      Align = alTop
      Caption = #24037#24207#39044#35272#65288#35745#21010#24037#26102' = '#20934#22791' + '#21333#20214' '#215' '#25968#37327#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgComp: TStringGrid
      Left = 12
      Top = 34
      Width = 656
      Height = 176
      Align = alTop
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      ColWidths = (
        90
        150
        70
        60
        80
        80
        80)
    end
    object sgOps: TStringGrid
      Left = 12
      Top = 232
      Width = 656
      Height = 258
      Align = alClient
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 1
      ColWidths = (
        70
        160
        100
        110
        90
        90)
    end
  end
end
