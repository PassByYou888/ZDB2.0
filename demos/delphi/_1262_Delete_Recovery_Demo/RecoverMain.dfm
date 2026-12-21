object RecoverForm: TRecoverForm
  Left = 0
  Top = 0
  Caption = #35823#21024#36824#21407
  ClientHeight = 720
  ClientWidth = 1020
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Position = poScreenCenter
  Constraints.MinHeight = 700
  Constraints.MinWidth = 1028
  OnCreate = FormCreate
  OnClose = FormClose
  OnResize = FormResize
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1020
    Height = 122
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 24
      Top = 14
      Width = 300
      Height = 34
      Caption = #35823#21024#36824#21407
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Left = 24
      Top = 58
      Width = 960
      Height = 24
      AutoSize = False
      Caption = 'WHERE '#20889#38169#23601#20250#25226#19968#21315#34892#21024#20809#12290#27599#27425#21024#38500#21069#33258#21160#30041#19968#20221#24555#29031#65292#19968#26465#21629#20196#23601#33021#25343#22238#26469#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblSteps: TLabel
      Left = 24
      Top = 88
      Width = 960
      Height = 22
      AutoSize = False
      Caption = #24590#20040#29992#65306#9312' '#20934#22791' 1000 '#26465#35746#21333#12288#9313' '#27169#25311#35823#21024#12288#9314' '#36824#21407#21040#21024#38500#21069#65307#20877#28857#19968#27425#36824#21407#65292#30475#30475#23427#19981#20250#37325#22797#20889#20837#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clNavy
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 122
    Width = 1020
    Height = 62
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 1
    object btnSeed: TButton
      Left = 24
      Top = 10
      Width = 170
      Height = 38
      Caption = #9312' '#20934#22791' 1000 '#26465#35746#21333
      TabOrder = 0
      OnClick = On_Seed
    end
    object btnDelete: TButton
      Left = 206
      Top = 10
      Width = 210
      Height = 38
      Caption = #9313' '#27169#25311#35823#21024#65288'WHERE '#20889#38169#65289
      TabOrder = 1
      OnClick = On_Delete
    end
    object btnRestore: TButton
      Left = 428
      Top = 10
      Width = 190
      Height = 38
      Caption = #9314' '#36824#21407#21040#21024#38500#21069
      Default = True
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 2
      OnClick = On_Restore
    end
    object lblHint: TLabel
      Left = 634
      Top = 18
      Width = 360
      Height = 22
      Anchors = [akTop, akRight]
      AutoSize = False
      Caption = #34920#37324#30340#34892#25968#23601#26159#32467#35770#65292#19979#38754#30340#21015#34920#26159#35777#25454#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clGray
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 692
    Width = 1020
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
  object pnlCard: TPanel
    Left = 648
    Top = 184
    Width = 360
    Height = 505
    Align = alRight
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = 15328744
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 18
      Top = 18
      Width = 324
      Height = 72
      Align = alTop
      Alignment = taLeftJustify
      AutoSize = False
      Caption = #31561#24453#25805#20316
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210688
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
      ExplicitWidth = 300
    end
    object lblSub: TLabel
      Left = 18
      Top = 102
      Width = 324
      Height = 80
      Align = alTop
      AutoSize = False
      Caption = #20808#28857#8220#20934#22791' 1000 '#26465#35746#21333#8221#65292#20877#36896#19968#27425#35823#21024#12290
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
      ExplicitWidth = 300
    end
    object mmoEvidence: TMemo
      Left = 18
      Top = 190
      Width = 324
      Height = 297
      Align = alClient
      AlignWithMargins = True
      BorderStyle = bsNone
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
    end
  end
  object sgRows: TStringGrid
    Left = 12
    Top = 196
    Width = 624
    Height = 493
    Align = alClient
    AlignWithMargins = True
    ColCount = 5
    DefaultRowHeight = 24
    FixedCols = 0
    RowCount = 2
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Microsoft YaHei UI'
    Font.Style = []
    Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goColSizing, goRangeSelect, goRowSelect]
    ParentFont = False
    TabOrder = 3
  end
  object pnlEmpty: TPanel
    Left = 24
    Top = 208
    Width = 600
    Height = 469
    Align = alClient
    AlignWithMargins = True
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 4
    object lblEmpty: TLabel
      Left = 0
      Top = 0
      Width = 600
      Height = 469
      Align = alClient
      Alignment = taCenter
      AutoSize = False
      Caption = #34920#37324#29616#22312#26159#31354#30340' '#8212#8212' 0 '#34892
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 8421504
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
      WordWrap = True
    end
  end
end