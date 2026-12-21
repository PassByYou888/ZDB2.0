object ScaleForm: TScaleForm
  Left = 0
  Top = 0
  ClientHeight = 744
  ClientWidth = 1280
  Constraints.MinHeight = 700
  Constraints.MinWidth = 1000
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -16
  Font.Name = 'Microsoft YaHei UI'
  Font.Style = []
  OldCreateOrder = False
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnResize = FormResize
  PixelsPerInch = 96
  TextHeight = 21
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1280
    Height = 112
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 10
      Width = 700
      Height = 34
      Caption = 'title'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -26
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblPain: TLabel
      Left = 16
      Top = 48
      Width = 1240
      Height = 24
      Anchors = [akLeft, akTop, akRight]
      Caption = 'pain'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
    object lblRule: TLabel
      Left = 16
      Top = 80
      Width = 1240
      Height = 22
      Anchors = [akLeft, akTop, akRight]
      Caption = 'rule'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 6579300
      Font.Height = -14
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlButtons: TPanel
    Left = 0
    Top = 112
    Width = 1280
    Height = 58
    Align = alTop
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    TabOrder = 1
    object btnCreate: TButton
      Left = 12
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b1'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 0
      OnClick = On_Create
    end
    object btnSingle: TButton
      Left = 210
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b2'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 1
      OnClick = On_Single
    end
    object btnBatch: TButton
      Left = 408
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b3'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 2
      OnClick = On_Batch
    end
    object btnCheck: TButton
      Left = 606
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b4'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 3
      OnClick = On_Check
    end
    object btnRead: TButton
      Left = 804
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b5'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 4
      OnClick = On_Read
    end
    object btnReopen: TButton
      Left = 1002
      Top = 10
      Width = 190
      Height = 36
      Caption = 'b6'
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      TabOrder = 5
      OnClick = On_Reopen
    end
  end
  object pnlCard: TPanel
    Left = 880
    Top = 170
    Width = 400
    Height = 546
    Align = alRight
    BevelOuter = bvNone
    Color = 15329769
    ParentBackground = False
    TabOrder = 2
    object lblVerdict: TLabel
      Left = 18
      Top = 14
      Width = 364
      Height = 84
      Caption = 'verdict'
      AutoSize = False
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -21
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object lblSub: TLabel
      Left = 18
      Top = 102
      Width = 364
      Height = 56
      Caption = 'sub'
      AutoSize = False
      Font.Charset = DEFAULT_CHARSET
      Font.Color = 4210752
      Font.Height = -15
      Font.Name = 'Microsoft YaHei UI'
      Font.Style = []
      ParentFont = False
      WordWrap = True
    end
    object mmoOut: TMemo
      Left = 16
      Top = 168
      Width = 368
      Height = 364
      Anchors = [akLeft, akTop, akRight, akBottom]
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -16
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ScrollBars = ssBoth
      TabOrder = 0
      WordWrap = False
    end
  end
  object sgCells: TStringGrid
    Left = 0
    Top = 170
    Width = 880
    Height = 546
    Align = alClient
    ColCount = 6
    DefaultRowHeight = 28
    FixedCols = 0
    RowCount = 2
    Font.Charset = DEFAULT_CHARSET
    Font.Color = clWindowText
    Font.Height = -16
    Font.Name = 'Microsoft YaHei UI'
    Font.Style = []
    ParentFont = False
    TabOrder = 3
    OnSelectCell = Grid_Select
  end
  object sbStatus: TStatusBar
    Left = 0
    Top = 716
    Width = 1280
    Height = 28
    Align = alBottom
    Panels = <>
    SimplePanel = True
  end
end
